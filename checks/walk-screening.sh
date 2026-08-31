#!/usr/bin/env bash
# Walks the Empower cervical-screening pathway through clinical's REST API.
# No backend, no frontend, no SIL-hosted service.
CLINICAL="${CLINICAL_URL:-http://localhost:8082}"
KC="${KEYCLOAK_URL:-http://localhost:8081}"
REALM="${KEYCLOAK_REALM:-empower}"

tok() { curl -s -X POST "$KC/realms/$REALM/protocol/openid-connect/token" \
  -d grant_type=password -d client_id=clinical -d client_secret=clinical-secret \
  -d username=empower-admin -d password=admin \
  | python3 -c "import sys,json;print(json.load(sys.stdin).get('access_token',''))"; }

T=$(tok)
declare -a RESULTS
step() { # name method path payload
  local name="$1" method="$2" path="$3" payload="${4:-}"
  T=$(tok)
  local args=(-s -X "$method" "$CLINICAL$path" -H "Authorization: Bearer $T" -H "Content-Type: application/json")
  [ -n "$ORG" ] && args+=(-H "Clinical-Organization-ID: $ORG")
  [ -n "$FAC" ] && args+=(-H "Clinical-Facility-ID: $FAC")
  [ -n "$payload" ] && args+=(-d "$payload")
  RAW=$(curl "${args[@]}" -w $'\n%{http_code}')
  CODE="${RAW##*$'\n'}"; BODY="${RAW%$'\n'*}"
  if [[ "$CODE" =~ ^2 ]]; then printf "  ok   %-26s %s\n" "$name" "$CODE"; RESULTS+=("PASS $name")
  else printf "  FAIL %-26s %s  %s\n" "$name" "$CODE" "$(echo "$BODY" | head -c 150)"; RESULTS+=("FAIL $name"); fi
}
jget() { echo "$BODY" | python3 -c "import sys,json;print(json.load(sys.stdin).get('$1',''))" 2>/dev/null; }

ORG=""; FAC=""
echo "── provisioning ──"
step tenant POST /api/v1/tenants '{"name":"Empower Demo Clinic","phoneNumber":"+254700000000","identifiers":[{"type":"SladeCode","value":"900001"}]}'
ORG=$(jget id)
step facility POST /api/v1/facilities '{"name":"Empower Demo Facility","phone":"+254700000001","active":true,"country":"KE","address":"Nairobi","description":"screening site","identifier":{"type":"SladeCode","value":"900001"}}'
FAC=$(jget id)
echo "  ORG=$ORG FAC=$FAC"

echo "── patient & encounter ──"
step patient POST /api/v1/patient '{"firstName":"Amina","lastName":"Wanjiru","gender":"female","birthDate":"1985-04-12","identifiers":[{"type":"NATIONAL_ID","value":"12345678"}],"contacts":[{"type":"PHONE_NUMBER","value":"+254711111111"}]}'
PID=$(jget id)
step episode-of-care POST /api/v1/episode-of-care "{\"status\":\"active\",\"patientID\":\"$PID\"}"
EOC=$(jget id)
step encounter POST /api/v1/encounter "{\"episodeOfCareID\":\"$EOC\"}"
ENC=$(jget results)
echo "        encounter body: $(echo "$BODY" | head -c 200)"
echo "  PID=$PID EOC=$EOC ENC=$ENC"

echo "── screening ──"
step consent POST /api/v1/consent "{\"decision\":\"permit\",\"encounterID\":\"$ENC\",\"screeningType\":\"CERVICAL_CANCER_SCREENING\"}"
step questionnaires GET /api/v1/questionnaires
echo "        questionnaires body: $(echo "$BODY" | head -c 120)"
step observation-hpv POST /api/v1/observations "{\"status\":\"final\",\"concept\":\"HPV\",\"encounterID\":\"$ENC\",\"value\":\"POSITIVE\"}"
step associated-resources GET "/api/v1/encounter/$ENC/associated-resources"
step screening-report GET "/api/v1/screening-report?encounterID=$ENC"
step referral POST /api/v1/refer "{\"encounterID\":\"$ENC\",\"referralType\":\"DIAGNOSTICS\",\"notes\":\"HPV positive - refer for colposcopy\",\"usageContext\":\"CERVICAL_CANCER_SCREENING\",\"facility\":{\"fhirOrganisationID\":\"$FAC\"}}"
step end-screening PATCH "/api/v1/encounter/end-screening/$ENC"

echo
echo "── summary ──"
printf '%s\n' "${RESULTS[@]}" | sort | uniq -c
