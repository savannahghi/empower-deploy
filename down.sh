#!/usr/bin/env bash
# Stop the services up.sh started on the host.
#
# The containers are left running: `docker compose stop` handles those, and
# whether to stop them is a separate decision from restarting a service.
#
# Ports are used to find the processes rather than names, because `go run`
# compiles clinical to a temporary binary and runs it as a child — the child is
# what holds 8082, so killing the parent alone leaves the port taken.
set -uo pipefail

say() { printf "  %-22s %s\n" "$1" "$2"; }

listeners() {
  lsof -ti "tcp:$1" -sTCP:LISTEN 2>/dev/null
}

stop_port() {
  local name=$1 port=$2
  local pids
  read -ra pids <<< "$(listeners "$port" | tr '\n' ' ')"

  if [[ ${#pids[@]} -eq 0 ]]; then
    say "$name" "not running"

    return
  fi

  kill "${pids[@]}" 2>/dev/null

  for _ in $(seq 1 10); do
    [[ -z $(listeners "$port") ]] && { say "$name" "stopped"; return; }
    sleep 1
  done

  read -ra pids <<< "$(listeners "$port" | tr '\n' ' ')"
  [[ ${#pids[@]} -gt 0 ]] && kill -9 "${pids[@]}" 2>/dev/null
  say "$name" "stopped (forced)"
}

echo "── services ──"
stop_port frontend 4200
stop_port backend 8000
stop_port clinical 8082

# Celery listens on nothing, so it is matched by command line instead. It is
# also the one that starts twice if up.sh is run on top of a running stack.
CELERY="celery -A sil_advantage.config worker"
if pkill -f "$CELERY" 2>/dev/null; then
  sleep 1
  pkill -9 -f "$CELERY" 2>/dev/null
  say celery "stopped"
else
  say celery "not running"
fi

echo
echo "  containers are untouched; docker compose stop takes those down too"
