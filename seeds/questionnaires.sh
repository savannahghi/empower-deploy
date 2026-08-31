#!/usr/bin/env bash
# Load the screening questionnaires into HAPI.
#
# clinical serves these through /api/v1/questionnaires; the screening screens
# read them by name, so they must exist before a screening can be recorded.
set -euo pipefail
BASE="${HAPI_FHIR_BASE_URL:-http://localhost:8090/fhir}"
HERE=$(cd "$(dirname "$0")" && pwd)

ok=0
fail=0
for file in "$HERE"/../fixtures/questionnaires/*.json; do
  id=$(python3 -c "import json,sys;print(json.load(open(sys.argv[1]))['id'])" "$file")
  code=$(curl -s -o /dev/null -w "%{http_code}" -X PUT "$BASE/Questionnaire/$id" \
    -H "Content-Type: application/fhir+json" --data-binary "@$file")
  if [ "$code" = "200" ] || [ "$code" = "201" ]; then
    ok=$((ok + 1))
    printf "  loaded %s\n" "$(basename "$file")"
  else
    fail=$((fail + 1))
    printf "  FAIL   %s -> %s\n" "$(basename "$file")" "$code"
  fi
done
echo "questionnaires: $ok ok, $fail failed"
