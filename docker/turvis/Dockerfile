# Turvis for this gate: the Turvis release image (built from the Turvis repository, `docker build -t
# turvis:<version> .` there) plus this gate's configuration and its trust view.
#
# The trust view (docs/specs/turvis/SPEC.md section 7.2) is generated here from the same registry files and
# converter as the `turvis-trust` and `registry` images, and delivered "by image": a registry edit applies after
# `docker compose up --build turvis` (ADR-011). Only gates/ and trust-anchors/ enter this build, so no platform
# apiKey is ever in a Turvis image layer.
#
# The gate's private key is NOT in the image: mount the PKCS#12 keystore read-only at /run/secrets/turvis/own.p12
# and pass its password in TURVIS_KEY_PASSWORD (see compose.yml).

ARG TURVIS_IMAGE=turvis:0.1.0-alpha

FROM python:3.13-alpine AS trust-build
RUN pip install --no-cache-dir pyyaml==6.0.2 cryptography==50.0.1
COPY scripts/registry-to-json.py /registry-to-json.py
# registry/gates for a deployment; local/network for the local gate network (local/compose.yaml).
ARG GATES_DIR=registry/gates
COPY ${GATES_DIR}/ /registry/gates/
COPY registry/trust-anchors/ /registry/trust-anchors/
RUN mkdir -p /registry/platforms /registry/authorities
ARG SOURCE_REVISION=unknown
RUN python3 /registry-to-json.py --source /registry --trust-out /srv/trust --source-revision "$SOURCE_REVISION"

FROM ${TURVIS_IMAGE}
COPY docker/turvis/turvis.yaml /etc/turvis/turvis.yaml
COPY --from=trust-build /srv/trust/turvis-trust.json /etc/turvis/trust/turvis-trust.json
