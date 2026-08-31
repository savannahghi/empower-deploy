"""Create the public Keycloak client the browser app authenticates with.

The frontend runs in a browser, so it cannot hold a client secret. It needs a
public client with PKCE, which the confidential `clinical` client is not.
"""
import os

import requests

KEYCLOAK = os.getenv("KEYCLOAK_BASE_URL", "http://localhost:8081")
REALM = os.getenv("KEYCLOAK_REALM", "empower")
ADMIN_USER = os.getenv("KEYCLOAK_ADMIN_USER", "admin")
ADMIN_PASSWORD = os.getenv("KEYCLOAK_ADMIN_PASSWORD", "admin")
CLIENT_ID = os.getenv("NG_APP_KEYCLOAK_CLIENT_ID", "empower-frontend")
ORIGIN = os.getenv("NG_APP_KEYCLOAK_REDIRECT_URI", "http://localhost:4200")


def admin_token() -> str:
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

    return response.json()["access_token"]


def main() -> None:
    session = requests.Session()
    session.headers["Authorization"] = f"Bearer {admin_token()}"

    definition = {
        "clientId": CLIENT_ID,
        "name": "Empower frontend",
        "publicClient": True,
        "standardFlowEnabled": True,
        "directAccessGrantsEnabled": False,
        "serviceAccountsEnabled": False,
        "redirectUris": [f"{ORIGIN}/*"],
        "webOrigins": [ORIGIN],
        "attributes": {"pkce.code.challenge.method": "S256"},
    }

    response = session.post(
        f"{KEYCLOAK}/admin/realms/{REALM}/clients", json=definition, timeout=30
    )

    if response.status_code == 409:
        existing = session.get(
            f"{KEYCLOAK}/admin/realms/{REALM}/clients",
            params={"clientId": CLIENT_ID},
            timeout=30,
        ).json()
        session.put(
            f"{KEYCLOAK}/admin/realms/{REALM}/clients/{existing[0]['id']}",
            json=definition,
            timeout=30,
        ).raise_for_status()
        print(f"updated public client {CLIENT_ID} ({ORIGIN})")

        return

    response.raise_for_status()
    print(f"created public client {CLIENT_ID} ({ORIGIN})")


if __name__ == "__main__":
    main()
