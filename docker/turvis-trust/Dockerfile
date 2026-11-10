# Turvis trust view server (ADR-011 amendment, SPEC section 7.2): stock nginx serving turvis-trust.json and
# health.json that `registry-build` (docker/registry-build) generated from the mounted gates/ and
# trust-anchors/. The image holds only the nginx configuration, no registry data (ADR-011 amendment
# "registry data is mounted, not baked"). Mount the generated trust view read-only at /usr/share/nginx/html.
FROM nginx:stable-alpine

COPY docker/turvis-trust/nginx.conf /etc/nginx/conf.d/default.conf
RUN rm -rf /usr/share/nginx/html/*

# Internal only; a deployment that delivers the view by volume needs no network path at all.
EXPOSE 8080

CMD ["nginx", "-g", "daemon off;"]
