#!/bin/sh
# Registry build step (ADR-011 amendment "registry data is mounted, not baked"): convert and validate the MOUNTED
# registry sources and write the served documents into mounted output directories. Runs as a one-shot (Compose
# service `registry-build`, Kubernetes init container) before `registry`, `turvis-trust` and `turvis` start.
#
#   REGISTRY_SOURCE   source tree: gates/, platforms/, authorities/, trust-anchors/ (default /registry, read-only).
#                     platforms/*.yml carry plaintext apiKeys: mount them from a secret store, never bake them.
#   REGISTRY_OUT      output for the registry documents (/<type>.json, /<type>/<id>.json, health.json);
#                     empty = do not write them (a Turvis pod only needs the trust view and gets no platforms).
#   TRUST_OUT         output for turvis-trust.json + health.json; empty = do not write it.
#   SOURCE_REVISION   informational revision written into the trust view and health.json.
#   REGISTRY_CONVERTER  path of registry-to-json.py (default: the copy in the image; tests point at scripts/).
#
# Fails closed: any invalid source file (the converter names the file and the field) exits non-zero and leaves
# the previous output untouched, so the dependent services do not start on a half-written registry.
set -eu

SRC=${REGISTRY_SOURCE:-/registry}
OUT=${REGISTRY_OUT-/out/registry}
TRUST=${TRUST_OUT-/out/trust}
REV=${SOURCE_REVISION:-unknown}
CONVERTER=${REGISTRY_CONVERTER:-/usr/local/bin/registry-to-json.py}

# Only the source files themselves are copied, dereferenced: a Kubernetes ConfigMap/Secret mount has `..data`
# symlinks and hidden timestamp directories that are not registry files (CI validates the repository folder
# itself, stray files included).
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/registry" "$work/trust"
for d in gates platforms authorities trust-anchors; do
  mkdir -p "$work/src/$d"
  [ -d "$SRC/$d" ] || continue
  for f in "$SRC/$d"/*; do
    if [ -f "$f" ]; then cp -L "$f" "$work/src/$d/"; fi
  done
done

set -- --source "$work/src" --source-revision "$REV"
if [ -n "$OUT" ]; then set -- "$@" --out "$work/registry"; fi
if [ -n "$TRUST" ]; then set -- "$@" --trust-out "$work/trust"; fi
python3 "$CONVERTER" "$@"

# Replace the output in place (a mounted volume root cannot be renamed): new files first, each by rename,
# then remove what the new generation no longer has. health.json goes last, so a reader that sees the new
# health.json sees the whole new generation.
publish() { # $1 = generated dir, $2 = served dir
  mkdir -p "$2"
  (cd "$1" && find . -type d) | while read -r d; do mkdir -p "$2/$d"; done
  (cd "$1" && find . -type f ! -name health.json) | while read -r f; do
    cp "$1/$f" "$2/$f.tmp" && chmod 0644 "$2/$f.tmp" && mv -f "$2/$f.tmp" "$2/$f" || exit 1
  done
  (cd "$2" && find . -type f ! -name health.json) | while read -r f; do
    if [ ! -e "$1/$f" ]; then rm -f "$2/$f"; fi
  done
  cp "$1/health.json" "$2/health.json.tmp" && chmod 0644 "$2/health.json.tmp" && mv -f "$2/health.json.tmp" "$2/health.json"
}
if [ -n "$OUT" ]; then publish "$work/registry" "$OUT"; fi
if [ -n "$TRUST" ]; then publish "$work/trust" "$TRUST"; fi
echo "registry-build: published${OUT:+ registry to $OUT}${TRUST:+ trust view to $TRUST}"
