#!/usr/bin/env bash
# Runs the two-gate Postman collection with Newman (Docker image, host network) against the running
# stack: every folder except "9. Known issues". Exit code 0 = every assertion passed.
#
#   local/two-gate/smoke.sh                 all folders but 9
#   local/two-gate/smoke.sh "0. Health"     only the named top-level folder(s)
#
# Start the stack first: local/two-gate/gate.sh up
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PM="$HERE/postman"
COLLECTION=eFTI-Gate-two-gate.postman_collection.json
ENVIRONMENT=two-gate.postman_environment.json
NEWMAN_IMAGE=postman/newman:6.1.3-alpine

folders=("$@")
if [ ${#folders[@]} -eq 0 ]; then
  mapfile -t folders < <(python3 -c '
import json, sys
for f in json.load(open(sys.argv[1]))["item"]:
    if not f["name"].startswith("9."):
        print(f["name"])' "$PM/$COLLECTION")
fi

args=()
for f in "${folders[@]}"; do args+=(--folder "$f"); done

exec docker run --rm --network host -v "$PM":/etc/newman:ro "$NEWMAN_IMAGE" \
  run "$COLLECTION" -e "$ENVIRONMENT" "${args[@]}" \
  --timeout-request 120000 --reporters cli --reporter-cli-no-console
