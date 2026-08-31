"""Onboard an organisation and its first user from the command line.

Does the same work as POST /api/common/onboarding/facility_registration/, which
the sign-up screen calls. Both go through
sil_advantage.common.utilities.provisioning, so there is one implementation.

Usage:
    python onboard-org.py --name "Coast Screening Centre" --slade-code 2 \
        --email admin@coast.local --password admin
"""
import argparse
import os

import django

os.environ.setdefault("DJANGO_SETTINGS_MODULE", "sil_advantage.config.settings")
django.setup()

from sil_advantage.common.utilities.provisioning import (  # noqa: E402
    ProvisioningError,
    provision_organisation,
)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--name", required=True)
    parser.add_argument("--email", required=True)
    parser.add_argument(
        "--slade-code", type=int, help="defaults to the next unused code"
    )
    parser.add_argument("--password", default="admin")
    parser.add_argument("--phone", default="+254700000000")
    parser.add_argument("--first-name", default="Empower")
    parser.add_argument("--last-name", default="Admin")
    parser.add_argument("--address", default="Nairobi")
    args = parser.parse_args()

    try:
        result = provision_organisation(
            name=args.name,
            email=args.email,
            phone=args.phone,
            first_name=args.first_name,
            last_name=args.last_name,
            slade_code=args.slade_code,
            password=args.password,
            address=args.address,
        )
    except ProvisioningError as error:
        raise SystemExit(f"could not provision {args.name}: {error}")

    organisation = result.organisation
    state = "created" if result.created else "exists"
    queues = ", ".join(result.queues) if result.queues else "already present"

    print(f"{state}: {organisation.organisation_name}")
    print(f"  slade code : {organisation.slade_code}")
    print(f"  tenant     : {organisation.tenant_id}")
    print(f"  facility   : {result.facility_id}")
    print(f"  queues     : {queues}")
    print(f"  user       : {args.email}")
    print()
    print(f"sign in as {args.email} to reach {organisation.organisation_name}")


if __name__ == "__main__":
    main()
