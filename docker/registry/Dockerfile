# ADR-011 registry file server: stock nginx serving the documents that `registry-build`
# (docker/registry-build) generated from the MOUNTED registry sources. The image holds only the nginx
# configuration: no registry file and no platform apiKey is in any layer (ADR-011 amendment "registry data
# is mounted, not baked"). Mount the generated documents read-only at /usr/share/nginx/html.
FROM nginx:stable-alpine

COPY docker/registry/nginx.conf /etc/nginx/conf.d/default.conf
# nginx's default pages are not registry documents; the served directory is a mount.
RUN rm -rf /usr/share/nginx/html/*

# Internal only. The served documents contain live platform API keys (ADR-011), so this port must
# never be published beyond the Compose network or exposed by an ingress.
EXPOSE 8080

CMD ["nginx", "-g", "daemon off;"]
