#!/usr/bin/env bash
# Seed a fresh stack, in dependency order.
#
# Run once, after `docker compose up -d` and the Django migration, with
# clinical already running: creating the organisation registers it as a tenant
# on clinical, so clinical must be able to answer.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
PY="${PY:-$HERE/../backend/.venv/bin/python}"

set -a
# shellcheck disable=SC1091
source "$HERE/config/backend.env"
set +a

echo "── keycloak ──"
"$PY" "$HERE/seeds/keycloak-roles.py"
"$PY" "$HERE/seeds/keycloak-frontend-client.py"
"$PY" "$HERE/seeds/keycloak_claims.py"

echo "── fhir ──"
"$HERE/seeds/profiles.sh"
"$HERE/seeds/questionnaires.sh"

echo "── advantage ──"
"$PY" "$HERE/seeds/backend.py"
"$PY" "$HERE/seeds/clinical-link.py"
"$PY" "$HERE/seeds/screening-queues.py"

echo
echo "seeded."
