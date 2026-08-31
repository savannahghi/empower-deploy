# Empower

Empower is a cancer screening programme run by the Savannah Global Health
Institute with the Ministry of Health, Kenya. It is built from three services,
and this directory runs all of them on one machine.

| service | what it does | port |
| --- | --- | --- |
| [empower-frontend](https://github.com/savannahghi/empower-frontend) | Angular. One web app for the whole pathway. | 4200 |
| [empower-backend](https://github.com/savannahghi/empower-backend) | Django. Organisations, patients, visits, queues. | 8000 |
| [empower-clinical](https://github.com/savannahghi/empower-clinical) | Go. Every clinical record, stored as FHIR. | 8082 |

Around them: HAPI FHIR, Keycloak, two Postgres databases, Redis, NATS, MinIO and
Gotenberg — all in containers, all local. Nothing here needs an account with
anyone.

## Quick start

If you already have Docker, Go 1.25+, Node 20+ and Python 3.11:

```bash
mkdir empower && cd empower
git clone https://github.com/savannahghi/empower-frontend.git frontend
git clone https://github.com/savannahghi/empower-backend.git  backend
git clone https://github.com/savannahghi/empower-clinical.git clinical
git clone https://github.com/savannahghi/empower-deploy.git   deploy

cd backend && python3.11 -m venv .venv \
  && .venv/bin/pip install -r requirements/dev.txt && cd ..
cd frontend && npm ci
set -a && source ../deploy/config/frontend.env && set +a
node apps/advantage/set-env.ts
npx ng build advantage --configuration development
cd ../deploy

docker compose up -d               # wait about a minute
./up.sh                            # migrate, then start all four services
./seed.sh                          # once, on a fresh database
./checks/simulate-empower.sh       # 14 passes means it works
```

Then open <http://localhost:4200> and sign in as `admin@empower.local` /
`admin`.

The rest of this document explains each step, and what to do afterwards.

## How it fits together

```
browser ──► frontend (4200)             serves the built Angular app
                │
      ┌─────────┴─────────┐             which calls both services directly
      ▼                   ▼
backend (8000)      clinical (8082)
      │                   │
      │ Celery ──────────►│             registrations, visits, encounters
      ▼                   ▼
 Postgres (5433)    HAPI FHIR (8090) ──► Postgres
                          └──► MinIO (files), Gotenberg (PDFs)

Keycloak (8081) issues the token all three check.
```

The split to keep in mind: **the backend owns administration** — organisations,
users, patients, visits, queues — and **clinical owns the medical record**,
which it stores as FHIR in HAPI. Registering a patient in the backend creates a
FHIR Patient in clinical, and opening a visit creates an Encounter there. That
crossing happens on the Celery worker, and the Encounter it produces is what the
vitals, screening and referral screens write against. That is why the worker
has to be running.

## Prerequisites

| tool | version | why |
| --- | --- | --- |
| Docker | 20.10 or newer | Compose v2 syntax |
| Go | 1.25.4 or newer | the `go.mod` directive in clinical |
| Node | 20.19+ or 22.12+ | Angular 20 will not run on Node 19 |
| Python | 3.11 | the backend pins it |

Roughly 8 GB of RAM and 10 GB of *free* disk — a full disk fails the frontend
build with errors that never mention disk. Building the frontend is the heaviest
step; if memory is tight, stop the containers while it runs.

Check what you have:

```bash
docker --version && docker compose version --short
go version
node --version
python3.11 --version
```

If Node is too old, `nvm install 20 && nvm use 20` is the quickest fix. If
`python3.11` is not a command on your machine but `python3 --version` reports
3.11, use `python3` wherever this guide says `python3.11`.

## Get the code

The four repositories sit side by side, and the scripts here expect that layout,
so keep the directory names:

```bash
mkdir empower && cd empower
git clone https://github.com/savannahghi/empower-frontend.git frontend
git clone https://github.com/savannahghi/empower-backend.git  backend
git clone https://github.com/savannahghi/empower-clinical.git clinical
git clone https://github.com/savannahghi/empower-deploy.git   deploy
```

You should have:

```
empower/
├── backend/
├── clinical/
├── frontend/
└── deploy/      ← you are here
```

Inside `deploy/`, these are the files you run, and `config/` holds the only
files you edit:

```
README.md              this guide
docker-compose.yml     the container stack
up.sh                  start every service
down.sh                stop them again
seed.sh                seed a fresh stack

config/                one env file per service
keycloak/              realm/ and theme/
seeds/                 called by seed.sh
fixtures/              feature flags, questionnaires
tools/                 onboard an organisation, serve the built app
checks/                scripts that prove the stack works
```

## Install

Once per machine.

**The backend** needs a virtual environment:

```bash
cd backend
python3.11 -m venv .venv
.venv/bin/pip install -r requirements/dev.txt
```

Two or three minutes. Clinical needs nothing installed — Go fetches its modules
on first run.

**The frontend** needs its dependencies and a build:

```bash
cd ../frontend
npm ci
```

That is four thousand-odd packages and several minutes.

`advantage` is the name of the Angular application inside the frontend
repository, after the platform Empower is built on. It turns up in the build
command, the output path, the database name, the Celery queue and some role
names. It is not a second thing to install or clone.

The frontend reads its configuration at *build* time rather than run time, so
source the environment before building:

```bash
set -a && source ../deploy/config/frontend.env && set +a
node apps/advantage/set-env.ts
npx ng build advantage --configuration development
```

`set-env.ts` writes `src/environments/environment.ts` from the `NG_APP_*`
variables. The build then takes two to six minutes and ends with:

```
✔ Browser application bundle generation complete.
Build at: … - Hash: … - Time: …
```

The output lands in `frontend/dist/advantage/browser`, which is what gets
served.

## First run

Three steps, in this order, from `deploy/`.

### 1. Start the containers

```bash
docker compose up -d
```

This brings up HAPI FHIR and its Postgres, the Advantage Postgres, Keycloak,
Redis, NATS, MinIO and Gotenberg. Keycloak imports the realm from
`keycloak/realm/empower-realm.json` on first boot.

Wait until both of these answer:

```bash
curl -sf http://localhost:8081/realms/empower > /dev/null && echo "keycloak ok"
curl -sf http://localhost:8090/fhir/metadata  > /dev/null && echo "hapi ok"
```

HAPI takes about a minute to become ready. Give it that before moving on.

### 2. Start the services

```bash
./up.sh
```

This migrates the backend database, then starts clinical, the backend, a Celery
worker and the frontend file server, waiting for each in turn:

```
── containers ──
  keycloak               ready
  hapi                   ready
── clinical ──
  clinical               ready
── backend ──
  migrations             applied
  backend                ready
── frontend ──
  frontend               ready
```

Each service logs to `../.logs` — `clinical.log`, `backend.log`, `celery.log`,
`frontend.log`, and `migrate.log` for the migration. If a line above reads
`NOT READY` rather than `ready`, that service's log says why.

The Celery worker matters: patients, episodes and encounters reach clinical
through it, so without it the app works but nothing syncs.

### 3. Seed

```bash
./seed.sh
```

Run this once on a fresh database, and only after `./up.sh` — creating the
organisation registers it as a tenant on clinical, so clinical has to be
running. It is idempotent, so running it again is harmless.

In order, it creates:

| step | what it creates |
| --- | --- |
| `seeds/keycloak-roles.py` | 113 permission roles and `advantage-admin`, granted to the admin |
| `seeds/keycloak-frontend-client.py` | the public `empower-frontend` client, with PKCE |
| `seeds/keycloak_claims.py` | the `business_partner` claim on the realm and its clients |
| `seeds/profiles.sh` | 32 placeholder FHIR StructureDefinitions, one per resource type clinical writes. Clinical stamps `meta.profile` on everything it writes, and HAPI rejects a write whose profile is absent; these satisfy that without constraining anything |
| `seeds/questionnaires.sh` | the three screening questionnaires |
| `seeds/backend.py` | the demo organisation and the system admin |
| `seeds/clinical-link.py` | the organisation ↔ clinical tenant and facility link |
| `seeds/screening-queues.py` | the screening queues, named as the UI expects. Breast and cervical; prostate is skipped where the backend has no queue type for it |

## Check it worked

```bash
./checks/simulate-empower.sh
```

This registers a patient in the backend, opens a visit, queues them for
screening, then records consent, an observation and a referral in clinical
against the encounter the sync produced. You want:

```
── summary ──
  14 PASS
```

Two narrower checks are available: `checks/walk-screening.sh` exercises the
cervical pathway against clinical alone, and `checks/verify-fixes.sh`
spot-checks terminology, test dates and PDF rendering.

## Sign in

Open <http://localhost:4200>, click through to Keycloak, and sign in as:

```
admin@empower.local
admin
```

The application picker lists the platform's applications. **Empower Clinic** is
the screening one, and the only one this deployment configures — choose it.

From there: register a patient, start a visit, record vitals and an exam, run a
breast or cervical screening, order labs, prescribe, refer on.

## Adding an organisation

Either through the app at <http://localhost:4200/auth/sign-up>, which needs no
sign-in, or from the command line:

```bash
set -a && source config/backend.env && set +a
../backend/.venv/bin/python tools/onboard-org.py \
    --name "Coast Screening Centre" \
    --email admin@coast.local --password admin \
    --first-name Coast --last-name Admin
```

Both go through `POST /api/common/onboarding/facility_registration/` and produce
the same thing: the organisation, a tenant and facility on clinical, its
screening queues, and a Keycloak user who administers it.

A **slade code** is an organisation's numeric identifier — what the other tables
join on, and what a token carries to say which organisation the signed-in user
belongs to. It is issued as the highest in use plus one unless you pass
`--slade-code`.

The new administrator's password is shown once — on the success screen, or in
the command's output.

**A user reaches an organisation through the `business_partner` claim.** The
backend reads it from the token and looks up the organisation by slade code.
Where the claim is absent it falls back to `KEYCLOAK_DEFAULT_SLADE_CODE`, which
is why the demo admin needs no claim.

Two pieces of realm configuration make that claim exist, both handled by
`seed.sh` and `tools/onboard-org.py`:

- `business_partner` declared on the realm's user profile. Keycloak 24 and newer
  ignore attributes the profile does not declare.
- A protocol mapper on the `clinical` and `empower-frontend` clients.

Run `./seed.sh` again after anything that resets Keycloak's state, so both are
back in place.

Keycloak also wants a first and last name on every account; one without them
cannot sign in.

## Adding people

**User Setup → Users** in the sidebar: add a user, reset a password, assign a
role. Both actions show the new password in a toast — copy it before it fades.

Users live in Keycloak. These endpoints adapt its admin API to what the screens
expect:

| endpoint | purpose |
| --- | --- |
| `GET /api/common/users/` | the list, paginated and searchable |
| `POST /api/common/users/` | add a user, returns the password once |
| `POST /api/common/users/reset_password/` | issue a new password |
| `GET /api/common/realm_roles/` | the roles the form offers |
| `PATCH /api/common/realm_roles/` | set a user's roles |

Each is scoped to the signed-in administrator's organisation, so one
organisation cannot see or change another's staff.

Roles come from the realm. The 113 permission roles behind the UI's permission
checks are seeded by `seeds/keycloak-roles.py`; the form offers the grouping
roles, currently `advantage-admin`.

Managing users needs Keycloak admin credentials, which is why
`config/backend.env` carries `KEYCLOAK_ADMIN_USER` and
`KEYCLOAK_ADMIN_PASSWORD`.

## Everyday use

```bash
./up.sh                 # start everything
./down.sh               # stop the host services, leave the containers up
docker compose stop     # stop the containers, keep the data
docker compose down -v  # delete the data as well; re-seed afterwards
```

### Restarting a service

`up.sh` runs clinical, the backend, the Celery worker and the file server as
processes on the host rather than in containers, so after changing Go or Python
code:

```bash
./down.sh && ./up.sh
```

Running `up.sh` on top of a stack that is already up replaces nothing. The ports
are taken, so the new processes exit while the old ones keep answering — every
line still prints `ready`, and the code you changed is not the code running.
Celery binds no port, so it is the one that would quietly start a second time.

`down.sh` stops those four and leaves the containers alone, so the databases,
MinIO and the Keycloak realm are untouched by it.

### Rebuilding the frontend

```bash
cd ../frontend
set -a && source ../deploy/config/frontend.env && set +a
npx ng build advantage --configuration development
```

The file server picks up the new build on the next request, so there is nothing
to restart. A build takes two to six minutes; stop the containers first if
memory is short.

`ng serve` is deliberately not part of this. It rebuilds in memory, which is the
one resource this stack cannot spare, and the file server also answers
`/api/features/` and `/api/erp/me` — both of which the app fetches before it
will navigate anywhere after sign-in. Serving `dist/` also means what you test
is the bundle that would ship.

Check the whole pathway whenever you want:

```bash
./checks/simulate-empower.sh
```

## State and persistence

| action | Postgres, MinIO | Keycloak realm |
| --- | --- | --- |
| `./down.sh` then `./up.sh` | kept | kept |
| `docker compose stop` then `start` | kept | kept |
| `docker restart <service>` | kept | kept |
| `docker compose up -d` after editing compose | kept | **reset** |
| `docker compose down -v` | **deleted** | **reset** |

Keycloak runs in development mode and keeps its data inside the container, so
replacing the container resets the realm to
`keycloak/realm/empower-realm.json`. That file carries the realm, its three
clients and the admin user — but not the permission roles, so run `./seed.sh`
after a reset to put them back.

The same applies whenever Keycloak loses state for any other reason, such as the
container engine stopping abruptly or the disk filling up. The realm itself can
survive while the roles do not, and the symptom is every request failing with
`You do not have permission to perform this action` even though sign-in works.
`./seed.sh` is idempotent, so running it is always safe. To confirm the roles are
there:

```bash
curl -s "http://localhost:8081/realms/empower" > /dev/null && echo "realm ok"
```

and check the sidebar shows **User Setup** once signed in.

## Reference

### Ports

| service | port |
| --- | --- |
| frontend | 4200 |
| backend | 8000 |
| clinical | 8082 |
| Keycloak | 8081 |
| HAPI FHIR | 8090 |
| Gotenberg | 3000 |
| MinIO | 9000, console 9001 |
| NATS | 4222, monitor 8222 |
| Redis | 6379 |
| Advantage Postgres | 5433 |

The HAPI Postgres is reachable only from inside the compose network.

### Accounts

Local development values, none of them secret.

| what | value |
| --- | --- |
| app sign-in | `admin@empower.local` / `admin` |
| Keycloak admin | `admin` / `admin` at <http://localhost:8081> |
| Advantage Postgres | `advantage` / `advantage`, database `advantage` |
| HAPI Postgres | `hapi` / `hapi`, database `hapi` |
| MinIO | `minioadmin` / `minioadmin` |

### Configuration

| file | read by |
| --- | --- |
| `config/backend.env` | the backend and every seed script |
| `config/clinical.env` | clinical |
| `config/frontend.env` | the frontend, at build time |
| `config/advantage.env` | nothing here — a full settings reference for running the backend in a container |
| `fixtures/feature-flags.json` | served to the app as GrowthBook's feature endpoint |
| `fixtures/erp-me.json` | the workstation the app reads on sign-in |

Feature flags are read from disk on every request, so changing one takes effect
on the next page load with no rebuild.

Clinical resolves clinical terminology from a table built into the binary,
covering the concepts this codebase uses. To read from an OpenConceptLab server
instead, set `TERMINOLOGY_BACKEND=ocl` and a valid `OPENCONCEPTLAB_TOKEN` in
`config/clinical.env`.

### Scripts

| script | purpose |
| --- | --- |
| `up.sh` | migrate, then start every service in order |
| `down.sh` | stop the host services, leaving the containers up |
| `seed.sh` | run the seeds in dependency order |
| `tools/onboard-org.py` | add an organisation and its first user |
| `tools/serve-frontend.py` | serve the build, answer the feature endpoint |
| `checks/simulate-empower.sh` | one patient end to end across both services |
| `checks/walk-screening.sh` | the cervical screening pathway, clinical only |
| `checks/verify-fixes.sh` | spot-check terminology, test dates and PDF rendering |

The eight scripts in `seeds/` are called by `seed.sh` in order and rarely run
alone.

### Keycloak theme

The sign-in page is themed from `keycloak/theme/empower/`, mounted into the
container at `/opt/keycloak/themes`. After editing the CSS or the template:

```bash
docker restart empower-keycloak-1
```
