# Registry image of one gate of the local network (local/compose.yaml). Same converter and nginx as
# docker/registry/Dockerfile, with a different source folder:
#   registry/authorities, platforms, trust-anchors   the repository's (unchanged)
#   registry/gates                                    replaced by local/network/ (every gate of the network)
#   platforms/mock-edelivery.yml                      this gate's eDelivery loopback platform: its own
#                                                     AS4 address and certificate, from network/<GATE_ID>.yml
# Build context: the repository root.

FROM python:3.13-alpine AS registry-build
RUN pip install --no-cache-dir pyyaml==6.0.2 cryptography==50.0.1

COPY scripts/registry-to-json.py /registry-to-json.py
COPY registry/authorities/ /registry/authorities/
COPY registry/platforms/ /registry/platforms/
COPY registry/trust-anchors/ /registry/trust-anchors/
COPY local/network/ /registry/gates/

ARG GATE_ID
RUN test -n "$GATE_ID" && test -f "/registry/gates/$GATE_ID.yml" \
 || { echo "no local/network/$GATE_ID.yml - run the keygen service of this gate first" >&2; exit 1; } \
 && sed -e 's/^id: .*/id: mock-edelivery/' -e '/^countryCode:/d' -e 's/^eDeliveryUrl:/baseUrl:/' \
        "/registry/gates/$GATE_ID.yml" > /registry/platforms/mock-edelivery.yml \
 && echo 'headers: {}' >> /registry/platforms/mock-edelivery.yml

# Fails the build on any bad file (unknown key, missing required key, expired certificate, …).
RUN python3 /registry-to-json.py --source /registry --out /srv/registry --source-revision local

FROM nginx:stable-alpine
COPY docker/registry/nginx.conf /etc/nginx/conf.d/default.conf
COPY --from=registry-build /srv/registry /usr/share/nginx/html
EXPOSE 8080
CMD ["nginx", "-g", "daemon off;"]
