#!/usr/bin/env bash
# Local two-gate stack: EU-EE and EU-LV as two Compose projects that exchange AS4 messages.
#
#   local/two-gate/gate.sh up [ee|lv|all]      build, migrate, seed and start (default: all)
#   local/two-gate/gate.sh down [ee|lv|all]    stop and remove containers (data volumes stay)
#   local/two-gate/gate.sh reset [ee|lv|all]   down and delete the data volumes (next up re-seeds)
#   local/two-gate/gate.sh seed [ee|lv|all]    re-run only the sample-data Liquibase pipeline
#   local/two-gate/gate.sh ps [ee|lv|all]      container status
#   local/two-gate/gate.sh logs <ee|lv> [service...]
#   local/two-gate/gate.sh smoke               quick checks that both gates answer and talk to each other
#
# Ports, gates and the data are described in local/two-gate/README.md.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"

NETWORK=efti-g2g
SERVICES=(database archive-database liquibase liquibase-seed resql registry ruuter ruuter-xroad edelivery xml-mapper
          tara-mock tim-database tim-init tim ruuter-xroad-mock)

compose() { # gate, compose args...
  local gate=$1; shift
  docker compose -p "efti-$gate" --project-directory "$ROOT" \
    -f compose.yml -f local/two-gate/compose.two-gate.yml \
    --env-file .env --env-file "local/two-gate/$gate.env" "$@"
}

gates() {
  case "${1:-all}" in
    ee|lv) echo "$1" ;;
    all) echo "ee lv" ;;
    *) echo "unknown gate '$1' (ee, lv or all)" >&2; exit 2 ;;
  esac
}

ensure_network() {
  docker network inspect "$NETWORK" >/dev/null 2>&1 || docker network create "$NETWORK" >/dev/null
}

up() {
  python3 local/two-gate/prepare.py
  ensure_network
  for g in $(gates "${1:-all}"); do
    echo "== efti-$g: build and start"
    compose "$g" up -d --build --wait --wait-timeout 600 "${SERVICES[@]}"
  done
  ps "${1:-all}"
}

ps() {
  for g in $(gates "${1:-all}"); do
    echo "== efti-$g"
    compose "$g" ps -a --format 'table {{.Service}}\t{{.Status}}\t{{.Ports}}'
  done
}

case "${1:-}" in
  up) up "${2:-all}" ;;
  down) for g in $(gates "${2:-all}"); do compose "$g" down --remove-orphans; done ;;
  reset) for g in $(gates "${2:-all}"); do compose "$g" down -v --remove-orphans; done ;;
  seed) for g in $(gates "${2:-all}"); do compose "$g" run --rm liquibase-seed; done ;;
  ps) ps "${2:-all}" ;;
  logs) [ -n "${2:-}" ] || { echo "usage: $0 logs <ee|lv> [service...]" >&2; exit 2; }
        g=$(gates "$2"); shift 2; compose "$g" logs -f "$@" ;;
  smoke) exec bash local/two-gate/smoke.sh ;;
  *) sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac
