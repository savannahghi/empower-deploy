"""Teach Keycloak to carry the organisation a user belongs to.

The backend maps a signed-in user onto an organisation with the token's
`business_partner` claim, falling back to KEYCLOAK_DEFAULT_SLADE_CODE. Two
pieces of realm configuration make that claim exist:

  * `business_partner` declared on the realm's user profile — Keycloak 24+
    silently drops attributes the profile does not declare
  * a protocol mapper on each client that copies it into the token

Without them every user resolves to the default organisation, so a second
organisation's users would read the first one's data. Run on every fresh realm.
"""
import os

import requests

KEYCLOAK = os.getenv("KEYCLOAK_BASE_URL", "http://localhost:8081")
REALM = os.getenv("KEYCLOAK_REALM", "empower")
ADMIN_USER = os.getenv("KEYCLOAK_ADMIN_USER", "admin")
ADMIN_PASSWORD = os.getenv("KEYCLOAK_ADMIN_PASSWORD", "admin")
CLAIM = "business_partner"
CLIENTS = ("clinical", "empower-frontend")


def admin_session() -> requests.Session:
    response = requests.post(
        f"{KEYCLOAK}/realms/master/protocol/openid-connect/token",
        data={
            "grant_type": "password",
            "client_id": "admin-cli",
            "username": ADMIN_USER,
            "password": ADMIN_PASSWORD,
        },
        timeout=30,
    )
    response.raise_for_status()

    session = requests.Session()
    session.headers["Authorization"] = f"Bearer {response.json()['access_token']}"

    return session


def ensure_profile_attribute(session: requests.Session) -> None:
    url = f"{KEYCLOAK}/admin/realms/{REALM}/users/profile"
    profile = session.get(url, timeout=30).json()

    if any(a["name"] == CLAIM for a in profile.get("attributes", [])):
        print(f"  profile: {CLAIM} already declared")
        return

    profile.setdefault("attributes", []).append(
        {
            "name": CLAIM,
            "displayName": "Slade code of the user's organisation",
            "multivalued": False,
            "permissions": {"view": ["admin"], "edit": ["admin"]},
            "validations": {},
        }
    )
    session.put(url, json=profile, timeout=30).raise_for_status()
    print(f"  profile: declared {CLAIM}")


def ensure_claim_mapper(session: requests.Session, client_id: str) -> None:
    clients = session.get(
        f"{KEYCLOAK}/admin/realms/{REALM}/clients",
        params={"clientId": client_id},
        timeout=30,
    ).json()

    if not clients:
        print(f"  {client_id}: absent, skipped")
        return

    uid = clients[0]["id"]
    existing = session.get(
        f"{KEYCLOAK}/admin/realms/{REALM}/clients/{uid}/protocol-mappers/models",
        timeout=30,
    ).json()

    if any(m["name"] == CLAIM for m in existing):
        print(f"  {client_id}: mapper already present")
        return

    session.post(
        f"{KEYCLOAK}/admin/realms/{REALM}/clients/{uid}/protocol-mappers/models",
        json={
            "name": CLAIM,
            "protocol": "openid-connect",
            "protocolMapper": "oidc-usermodel-attribute-mapper",
            "config": {
                "user.attribute": CLAIM,
                "claim.name": CLAIM,
                "jsonType.label": "String",
                "access.token.claim": "true",
                "id.token.claim": "true",
                "userinfo.token.claim": "true",
            },
        },
        timeout=30,
    ).raise_for_status()
    print(f"  {client_id}: mapper created")


def main() -> None:
    session = admin_session()
    ensure_profile_attribute(session)

    for client_id in CLIENTS:
        ensure_claim_mapper(session, client_id)


if __name__ == "__main__":
    main()
