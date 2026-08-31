#!/usr/bin/env bash
# Bring the whole Empower stack up.
#
# Order matters: the containers first, then clinical once HAPI answers, then
# the backend, then the frontend. On a fresh database run seed.sh once,
# after this script has started clinical.
set -uo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(dirname "$HERE")
LOGS=${LOGS:-$ROOT/.logs}
mkdir -p "$LOGS"

say() { printf "  %-22s %s\n" "$1" "$2"; }

wait_for() {
  local name=$1 url=$2 tries=${3:-60}
  for _ in $(seq 1 "$tries"); do
    curl -sf -o /dev/null --max-time 5 "$url" && { say "$name" "ready"; return 0; }
    sleep 5
  done
  say "$name" "NOT READY after $((tries * 5))s"
  return 1
}

echo "── containers ──"
docker compose -f "$HERE/docker-compose.yml" up -d >/dev/null 2>&1
wait_for keycloak "http://localhost:8081/realms/empower"
wait_for hapi "http://localhost:8090/fhir/metadata" 90

echo "── clinical ──"
set -a && source "$HERE/config/clinical.env" && set +a
(cd "$ROOT/clinical" && nohup go run . > "$LOGS/clinical.log" 2>&1 &)
wait_for clinical "http://localhost:8082/ide" 90

echo "── backend ──"
set -a && source "$HERE/config/backend.env" && set +a
cd "$ROOT/backend"
.venv/bin/python manage.py migrate --noinput > "$LOGS/migrate.log" 2>&1 \
  && say migrations applied || say migrations "FAILED, see $LOGS/migrate.log"
nohup .venv/bin/python manage.py runserver 0.0.0.0:8000 --noreload > "$LOGS/backend.log" 2>&1 &
nohup .venv/bin/celery -A sil_advantage.config worker -Q advantage_tasks -l warning \
  --concurrency=1 > "$LOGS/celery.log" 2>&1 &
wait_for backend "http://localhost:8000/"

echo "── frontend ──"
set -a && source "$HERE/config/frontend.env" && set +a
cd "$ROOT"
nohup backend/.venv/bin/python "$HERE/tools/serve-frontend.py" \
  frontend/dist/advantage/browser > "$LOGS/frontend.log" 2>&1 &
wait_for frontend "http://localhost:4200/"

echo
echo "  open http://localhost:4200 and sign in as admin@empower.local / admin"
echo "  logs in $LOGS"
