"""Register the Advantage organisation with clinical and record the linkage.

Advantage is the system of record; clinical mirrors its data as FHIR. The sync
addresses a tenant with `Organisation.tenant_id` and a facility with
`OrgUnit.facility_id`, both of which are ids clinical hands back on
registration. `OrgUnit.erp_id` is the branch id the client sends as X-Branch.
"""
import os
import uuid

import django
import requests

os.environ.setdefault("DJANGO_SETTINGS_MODULE", "sil_advantage.config.settings")
django.setup()

from django.conf import settings  # noqa: E402
from django.core.cache import cache  # noqa: E402

from sil_advantage.common.models import OrgUnit, Organisation  # noqa: E402
from sil_advantage.sil_auth.keycloak import service_account_token  # noqa: E402

CLINICAL = settings.CLINICAL_SERVICE_URL
BRANCH_ID = uuid.UUID(os.getenv("SEED_BRANCH_ID", "22222222-2222-4222-8222-222222222222"))


def register(path: str, payload: dict, headers: dict) -> str:
    response = requests.post(
        f"{CLINICAL}{path}", json=payload, headers=headers, timeout=30
    )
    response.raise_for_status()

    return response.json()["id"]


def main() -> None:
    # Pin to the default organisation: .first() has no ordering, so once a
    # second organisation exists it can return either one.
    slade_code = int(settings.KEYCLOAK["DEFAULT_SLADE_CODE"] or 1)
    organisation = Organisation.objects.filter(slade_code=slade_code).first()
    if organisation is None:
        raise SystemExit(
            f"no organisation with slade code {slade_code}; run seeds/backend.py first"
        )

    # SILUser.profile is cached with no expiry and pickles its Organisation
    # with it, so a user who logged in before this ran would keep reading a
    # tenant_id of None for ever.
    cache.clear()

    slade_code = str(organisation.slade_code)
    headers = {"Authorization": f"Bearer {service_account_token()}"}

    if organisation.tenant_id is None:
        organisation.tenant_id = register(
            "/api/v1/tenants",
            {
                "name": organisation.organisation_name,
                "phoneNumber": str(organisation.phone_number),
                "identifiers": [{"type": "SladeCode", "value": slade_code}],
            },
            headers,
        )
        organisation.save(update_fields=["tenant_id"])
        print(f"registered tenant: {organisation.tenant_id}")
    else:
        print(f"tenant already linked: {organisation.tenant_id}")

    if OrgUnit.objects.filter(erp_id=BRANCH_ID).exists():
        unit = OrgUnit.objects.get(erp_id=BRANCH_ID)
        print(f"branch already linked: facility {unit.facility_id}")
        return

    # The tenant headers scope the facility to the organisation just registered.
    headers |= {
        "Clinical-Organization-ID": str(organisation.tenant_id),
        "Clinical-Facility-ID": str(organisation.tenant_id),
    }

    facility_id = register(
        "/api/v1/facilities",
        {
            "name": f"{organisation.organisation_name} Facility",
            "phone": str(organisation.phone_number),
            "active": True,
            "country": "KE",
            "address": "Nairobi",
            "description": "Empower screening site",
            "identifier": {"type": "SladeCode", "value": slade_code},
        },
        headers,
    )

    OrgUnit.objects.create(
        organisation=organisation,
        erp_id=BRANCH_ID,
        facility_id=facility_id,
        name=f"{organisation.organisation_name} Branch",
        orgunit_type="branch",
        phone_number=organisation.phone_number,
        created_by=uuid.uuid4(),
        updated_by=uuid.uuid4(),
    )
    print(f"registered facility: {facility_id} (erp_id={BRANCH_ID})")


if __name__ == "__main__":
    main()
