#!/usr/bin/env bash
# Checks the terminology, test-date and PDF fixes against a running stack.
CLINICAL="${CLINICAL_URL:-http://localhost:8082}"
KC="${KEYCLOAK_URL:-http://localhost:8081}"
REALM="${KEYCLOAK_REALM:-empower}"
HAPI="${HAPI_URL:-http://localhost:8090/fhir}"

tok() { curl -s --max-time 30 -X POST "$KC/realms/$REALM/protocol/openid-connect/token" \
  -d grant_type=password -d client_id=clinical -d client_secret=clinical-secret \
  -d username=empower-admin -d password=admin \
  | python3 -c "import sys,json;print(json.load(sys.stdin).get('access_token',''))"; }

T=$(tok)
[ -z "$T" ] && { echo "no token"; exit 1; }

req() { # method path payload
  curl -s --max-time 90 -X "$1" "$CLINICAL$2" \
    -H "Authorization: Bearer $(tok)" -H "Content-Type: application/json" \
    ${ORG:+-H "Clinical-Organization-ID: $ORG"} ${FAC:+-H "Clinical-Facility-ID: $FAC"} \
    ${3:+-d "$3"} -w $'\n%{http_code}'
}
jget() { python3 -c "import sys,json;print(json.load(sys.stdin).get('$1',''))" 2>/dev/null; }

ORG="$1"; FAC="$2"; ENC="$3"
echo "org=$ORG facility=$FAC encounter=$ENC"

echo
echo "1. observation gets a real LOINC code"
R=$(req POST /api/v1/observations "{\"status\":\"final\",\"concept\":\"WEIGHT\",\"encounterID\":\"$ENC\",\"value\":\"81\"}")
CODE="${R##*$'\n'}"; BODY="${R%$'\n'*}"
echo "   HTTP $CODE"
OBS=$(echo "$BODY" | jget id)
if [ -n "$OBS" ]; then
  curl -s --max-time 30 "$HAPI/Observation/$OBS" -H 'Accept: application/fhir+json' \
    | python3 -c "
import sys,json
r=json.load(sys.stdin)
c=(r.get('code',{}).get('coding') or [{}])[0]
print('   code =', repr(c.get('code')), '| display =', repr(c.get('display')))
"
else
  echo "   $BODY" | head -c 200; echo
fi

echo
echo "2. tests accepted without a date"
R=$(req POST /api/v1/tests "{\"testType\":\"MAMMOGRAM\",\"input\":{\"encounterID\":\"$ENC\",\"findings\":\"Negative (BIRADS 1)\",\"usageContext\":\"BREAST_CANCER_SCREENING\"}}")
echo "   HTTP ${R##*$'\n'}"
echo "   ${R%$'\n'*}" | head -c 200; echo

echo
echo "3. weight is now findable by LOINC code"
curl -s --max-time 30 "$HAPI/Observation?encounter=Encounter/$ENC&code=29463-7&_summary=count" \
  -H 'Accept: application/fhir+json' | python3 -c "import sys,json;print('   matches:',json.load(sys.stdin).get('total'))"
