"""Create one Keycloak realm role per Advantage permission.

Authorisation compares a viewset's required permission names against the user's
stored list, which is filled from the token's realm roles. The roles therefore
carry the permission names, grouped under a composite that grants all of them.
"""
import os

import django
import requests

os.environ.setdefault("DJANGO_SETTINGS_MODULE", "sil_advantage.config.settings")
django.setup()

from sil_advantage.permissions import perms  # noqa: E402

KEYCLOAK = os.getenv("KEYCLOAK_BASE_URL", "http://localhost:8081")
REALM = os.getenv("KEYCLOAK_REALM", "empower")
ADMIN_USER = os.getenv("KEYCLOAK_ADMIN_USER", "admin")
ADMIN_PASSWORD = os.getenv("KEYCLOAK_ADMIN_PASSWORD", "admin")
ADMIN_ROLE = "advantage-admin"
GRANT_TO = os.getenv("KEYCLOAK_SEED_USER", "empower-admin")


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


# Checked by the frontend's route guards but absent from sil_advantage.permissions,
# so the registry alone leaves screens such as Screenings returning 403.
UI_ONLY_PERMISSIONS = [
    "auth.role_view",
    "auth.user_view",
    "erp.currency_manage",
    "erp.customer_manage",
    "erp.payment_method_manage",
    "erp.perform_etims_operations",
    "erp.pricelist_manage",
    "erp.product_service_manage",
    "erp.store_inventory_list",
    "erp.tax_manage",
]


def permission_names() -> list[str]:
    return sorted(
        {
            value.name
            for value in vars(perms).values()
            if hasattr(value, "name") and hasattr(value, "children")
        }
        | set(UI_ONLY_PERMISSIONS)
    )


def create_role(session: requests.Session, name: str) -> None:
    response = session.post(
        f"{KEYCLOAK}/admin/realms/{REALM}/roles",
        json={"name": name},
        timeout=30,
    )

    # 409 means it already exists.
    if response.status_code not in (201, 409):
        response.raise_for_status()


def main() -> None:
    session = requests.Session()
    session.headers["Authorization"] = f"Bearer {admin_token()}"

    names = permission_names()
    for name in names:
        create_role(session, name)

    create_role(session, ADMIN_ROLE)
    print(f"roles: {len(names)} permissions + {ADMIN_ROLE}")

    roles = [
        session.get(
            f"{KEYCLOAK}/admin/realms/{REALM}/roles/{name}", timeout=30
        ).json()
        for name in names
    ]

    session.post(
        f"{KEYCLOAK}/admin/realms/{REALM}/roles/{ADMIN_ROLE}/composites",
        json=roles,
        timeout=60,
    ).raise_for_status()
    print(f"{ADMIN_ROLE} now grants all {len(roles)} permissions")

    users = session.get(
        f"{KEYCLOAK}/admin/realms/{REALM}/users",
        params={"username": GRANT_TO, "exact": "true"},
        timeout=30,
    ).json()

    if not users:
        print(f"user {GRANT_TO} not found; skipping grant")
        return

    admin_role = session.get(
        f"{KEYCLOAK}/admin/realms/{REALM}/roles/{ADMIN_ROLE}", timeout=30
    ).json()

    session.post(
        f"{KEYCLOAK}/admin/realms/{REALM}/users/{users[0]['id']}/role-mappings/realm",
        json=[admin_role],
        timeout=30,
    ).raise_for_status()
    print(f"granted {ADMIN_ROLE} to {GRANT_TO}")


if __name__ == "__main__":
    main()
