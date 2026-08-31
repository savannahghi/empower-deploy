"""Seed the rows the backend needs before it will accept any write.

An organisation for authenticated users to be mapped onto, and the system
admin every create looks up to stamp audit fields with.
"""
import os
import uuid
from datetime import date

import django

os.environ.setdefault("DJANGO_SETTINGS_MODULE", "sil_advantage.config.settings")
django.setup()

from django.conf import settings  # noqa: E402

from sil_advantage.common.models import Organisation  # noqa: E402
from sil_advantage.sil_auth.models import SILUser  # noqa: E402

slade_code = int(settings.KEYCLOAK["DEFAULT_SLADE_CODE"] or 1)
actor = uuid.uuid4()

organisation, created = Organisation.objects.get_or_create(
    slade_code=slade_code,
    defaults={
        "organisation_name": "Empower Demo Clinic",
        "email_address": "clinic@empower.local",
        "phone_number": "+254700000000",
        "financial_year_start_date": date(date.today().year, 1, 1),
        "created_by": actor,
        "updated_by": actor,
    },
)

print(
    f"{'created' if created else 'exists'}: {organisation.organisation_name} "
    f"(slade_code={organisation.slade_code})"
)

admin_email = settings.SYSTEM_ADMIN_EMAIL
admin = SILUser.objects.filter(email=admin_email).first()

if admin is None:
    admin = SILUser(email=admin_email, guid=uuid.uuid4())
    admin.set_unusable_password()
    admin.save()
    print(f"created: system admin {admin_email}")
else:
    print(f"exists: system admin {admin_email}")
