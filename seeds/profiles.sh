#!/usr/bin/env bash
# Seeds minimal StructureDefinitions into HAPI.
#
# clinical stamps meta.profile = {HAPI_FHIR_BASE_URL}/StructureDefinition/{lowercase resourceType}
# on EVERY resource it writes (hapi_fhir/helpers.go:18, "validated against a SGHI FHIR profile").
# Those profiles are not in any of the three repos. These placeholders let the pathway run;
# the real SGHI IG must be sourced and seeded before this is a faithful release.
set -euo pipefail
BASE="${HAPI_FHIR_BASE_URL:-http://localhost:8090/fhir}"
# Every resource type clinical writes, taken from the CreateFHIR* methods in
# infrastructure/datastore. A type missing here fails validation at write time.
TYPES="Organization Location Patient Encounter EpisodeOfCare Consent Observation Questionnaire
QuestionnaireResponse ServiceRequest DiagnosticReport Condition CarePlan MedicationRequest Task
Appointment Media RiskAssessment Composition AllergyIntolerance Specimen PlanDefinition ActivityDefinition
DocumentReference Medication MedicationDispense MedicationStatement Practitioner PractitionerRole
Procedure Subscription Substance"
ok=0; fail=0
for T in $TYPES; do
  ID=$(echo "$T" | tr '[:upper:]' '[:lower:]')
  code=$(curl -s -o /dev/null -w "%{http_code}" -X PUT "$BASE/StructureDefinition/$ID" \
    -H "Content-Type: application/fhir+json" -d "{
      \"resourceType\":\"StructureDefinition\",\"id\":\"$ID\",
      \"url\":\"$BASE/StructureDefinition/$ID\",\"name\":\"${T}Profile\",
      \"status\":\"active\",\"kind\":\"resource\",\"abstract\":false,\"type\":\"$T\",
      \"baseDefinition\":\"http://hl7.org/fhir/StructureDefinition/$T\",\"derivation\":\"constraint\"}")
  if [ "$code" = "200" ] || [ "$code" = "201" ]; then ok=$((ok+1)); else fail=$((fail+1)); echo "  FAIL $ID -> $code"; fi
done
echo "profiles seeded: $ok ok, $fail failed"
