#!/usr/bin/env bash
# Walk one patient through Empower end to end, across both services.
#
# Registration and the queue happen in Advantage; the screening itself happens
# in clinical against the encounter Advantage's sync produced. Nothing here
# talks to a SIL service.
set -uo pipefail

ADVANTAGE=${ADVANTAGE_URL:-http://localhost:8000}
CLINICAL=${CLINICAL_URL:-http://localhost:8082}
KC=${KEYCLOAK_BASE_URL:-http://localhost:8081}
REALM=${KEYCLOAK_REALM:-empower}
CLIENT=${KEYCLOAK_CLIENT_ID:-clinical}
SECRET=${KEYCLOAK_CLIENT_SECRET:-clinical-secret}
DB=${ADVANTAGE_DB_CONTAINER:-empower-advantage-db-1}

CL=11111111-1111-4111-8111-111111111111
BR=22222222-2222-4222-8222-222222222222
DP=33333333-3333-4333-8333-333333333333
WS=44444444-4444-4444-8444-444444444444

RESULTS=()
BODY=""

user_token() {
  curl -s -X POST "$KC/realms/$REALM/protocol/openid-connect/token" \
    -d grant_type=password -d "client_id=$CLIENT" -d "client_secret=$SECRET" \
    -d username=empower-admin -d password=admin |
    python3 -c 'import sys,json;print(json.load(sys.stdin).get("access_token",""))'
}

service_token() {
  curl -s -X POST "$KC/realms/$REALM/protocol/openid-connect/token" \
    -d grant_type=client_credentials -d "client_id=$CLIENT" -d "client_secret=$SECRET" |
    python3 -c 'import sys,json;print(json.load(sys.stdin).get("access_token",""))'
}

sql() { docker exec "$DB" psql -U advantage -d advantage -t -c "$1" | tr -d ' \n'; }
jget() { echo "$BODY" | python3 -c "import sys,json;print(json.load(sys.stdin).get('$1',''))" 2>/dev/null; }

# step <name> <service> <method> <path> [json]
step() {
  local name=$1 service=$2 method=$3 path=$4 payload=${5:-}
  local base args code

  if [ "$service" = advantage ]; then
    base=$ADVANTAGE
    args=(-H "Authorization: Bearer $UTOK")
  else
    base=$CLINICAL
    args=(-H "Authorization: Bearer $STOK"
          -H "Clinical-Organization-ID: $ORG" -H "Clinical-Facility-ID: $FAC")
  fi

  args+=(-H "Content-Type: application/json" -H "X-Cluster: $CL" -H "X-Branch: $BR"
         -H "X-Department: $DP" -H "X-Workstation: $WS")
  [ -n "$payload" ] && args+=(-d "$payload")

  # One request only: a second would duplicate every write.
  local raw
  raw=$(curl -s -w '\n%{http_code}' -X "$method" "${args[@]}" "$base$path")
  code=${raw##*$'\n'}
  BODY=${raw%$'\n'*}

  if [[ $code =~ ^2 ]]; then
    printf "  ok   %-24s %-9s %s\n" "$name" "$service" "$code"
    RESULTS+=("PASS $name")
  else
    printf "  FAIL %-24s %-9s %s  %s\n" "$name" "$service" "$code" "$(echo "$BODY" | head -c 120)"
    RESULTS+=("FAIL $name")
  fi
}

UTOK=$(user_token); STOK=$(service_token)
[ -z "$UTOK" ] && { echo "could not authenticate against Keycloak"; exit 1; }

ORG=$(sql "select tenant_id from common_organisation limit 1;")
FAC=$(sql "select facility_id from common_orgunit limit 1;")
[ -z "$ORG" ] || [ -z "$FAC" ] && { echo "run seed.sh first"; exit 1; }
echo "tenant=$ORG facility=$FAC"

NID=$(( RANDOM * RANDOM % 90000000 + 10000000 ))

echo "── advantage: registration ──"
step patient advantage POST /api/patients/patients/ \
  "{\"person\":{\"first_name\":\"Simulated\",\"last_name\":\"Patient\",\"gender\":\"FEMALE\",\"date_of_birth\":\"1990-05-05\",\"person_ids\":[{\"id_document_type\":\"nationalID\",\"id_value\":\"$NID\"}]}}"
PATIENT=$(jget id)

# The patient syncs on a Celery worker while the visit syncs in-request, and the
# episode of care needs the patient's clinical id. Wait rather than race.
CLINICAL_ID=""
for _ in $(seq 1 20); do
  CLINICAL_ID=$(sql "select clinical_id from patients_patient where id='$PATIENT';")
  [ -n "$CLINICAL_ID" ] && break
  sleep 3
done
printf "  %-4s %-24s %s\n" "->" "patient synced" "${CLINICAL_ID:-<not synced>}"

step visit advantage POST /api/visits/visits/ \
  "{\"patient\":\"$PATIENT\",\"visit_type\":\"AMB\",\"status\":\"PLANNED\",\"billing_class\":\"CASH\"}"
VISIT=$(jget id)

step queue advantage POST /api/visits/queues/ \
  '{"name":"Cervical Screening","queue_type":"CERVICAL CANCER SCREENING"}'
QUEUE=$(jget id)

step service-request advantage POST /api/visits/service_requests/ \
  "{\"visit\":\"$VISIT\",\"queue\":\"$QUEUE\"}"
SR=$(jget id)

echo "── sync: advantage → clinical ──"
EOC=""; ENC=""
for _ in $(seq 1 20); do
  EOC=$(sql "select episode_of_care_id from visits_visit where id='$VISIT';")
  ENC=$(sql "select encounter_id from visits_servicerequest where id='$SR';")
  [ -n "$CLINICAL_ID" ] && [ -n "$EOC" ] && [ -n "$ENC" ] && break
  sleep 3
done
printf "  %-12s %s\n" patient "${CLINICAL_ID:-<not synced>}"
printf "  %-12s %s\n" episode "${EOC:-<not synced>}"
printf "  %-12s %s\n" encounter "${ENC:-<not synced>}"
[ -n "$CLINICAL_ID" ] && RESULTS+=("PASS sync-patient") || RESULTS+=("FAIL sync-patient")
[ -n "$EOC" ] && RESULTS+=("PASS sync-episode") || RESULTS+=("FAIL sync-episode")
[ -n "$ENC" ] && RESULTS+=("PASS sync-encounter") || RESULTS+=("FAIL sync-encounter")
[ -z "$ENC" ] && { printf '%s\n' "${RESULTS[@]}" | sort | uniq -c; exit 1; }

echo "── clinical: screening ──"
step consent clinical POST /api/v1/consent \
  "{\"decision\":\"permit\",\"encounterID\":\"$ENC\",\"screeningType\":\"CERVICAL_CANCER_SCREENING\"}"
step questionnaire clinical GET "/api/v1/questionnaires?searchParam=Cervical"
step observation-hpv clinical POST /api/v1/observations \
  "{\"status\":\"final\",\"concept\":\"HPV\",\"encounterID\":\"$ENC\",\"value\":\"POSITIVE\"}"
step associated-resources clinical GET "/api/v1/encounter/$ENC/associated-resources"
step screening-report clinical GET "/api/v1/screening-report?encounterID=$ENC"
step referral clinical POST /api/v1/refer \
  "{\"encounterID\":\"$ENC\",\"referralType\":\"DIAGNOSTICS\",\"notes\":\"HPV positive - refer for colposcopy\",\"usageContext\":\"CERVICAL_CANCER_SCREENING\",\"facility\":{\"fhirOrganisationID\":\"$FAC\"}}"
step end-screening clinical PATCH "/api/v1/encounter/end-screening/$ENC"

echo
echo "── summary ──"
printf '%s\n' "${RESULTS[@]}" | sort | uniq -c
