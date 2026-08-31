"""Create the screening queues the client matches on.

The screening tab builds its list by matching a visit's service requests on
queue *name* — "Breast Cancer Screening", "Cervical Cancer Screening",
"Prostate Cancer Screening" — not on queue type. A queue named anything else
is invisible there however it is typed.
"""
import os
import uuid

import django

os.environ.setdefault("DJANGO_SETTINGS_MODULE", "sil_advantage.config.settings")
django.setup()

from django.conf import settings  # noqa: E402

from sil_advantage.common.models import Organisation  # noqa: E402
from sil_advantage.visits.models import Queue  # noqa: E402

CLUSTER = uuid.UUID("11111111-1111-4111-8111-111111111111")
BRANCH = uuid.UUID("22222222-2222-4222-8222-222222222222")
DEPARTMENT = uuid.UUID("33333333-3333-4333-8333-333333333333")
WORKSTATION = uuid.UUID("44444444-4444-4444-8444-444444444444")

QUEUES = [
    ("Breast Cancer Screening", "BREAST CANCER SCREENING"),
    ("Cervical Cancer Screening", "CERVICAL CANCER SCREENING"),
    ("Prostate Cancer Screening", "PROSTATE CANCER SCREENING"),
]


def main() -> None:
    # Pin to the default organisation: .first() has no ordering, so once a
    # second organisation exists it can return either one.
    slade_code = int(settings.KEYCLOAK["DEFAULT_SLADE_CODE"] or 1)
    organisation = Organisation.objects.filter(slade_code=slade_code).first()
    if organisation is None:
        raise SystemExit(
            f"no organisation with slade code {slade_code}; run seeds/backend.py first"
        )

    actor = uuid.uuid4()

    for name, queue_type in QUEUES:
        if not any(queue_type == choice for choice, _ in Queue._meta.get_field("queue_type").choices):
            print(f"skipped: {name} — {queue_type} is not a queue type in this version")
            continue

        queue, created = Queue.objects.get_or_create(
            name=name,
            organisation=organisation,
            defaults={
                "queue_type": queue_type,
                "cluster_id": CLUSTER,
                "branch_id": BRANCH,
                "department_id": DEPARTMENT,
                "workstation_id": WORKSTATION,
                "created_by": actor,
                "updated_by": actor,
            },
        )
        print(f"{'created' if created else 'exists'}: {queue.name} ({queue.queue_type})")


if __name__ == "__main__":
    main()
