FROM node:22-alpine AS build

WORKDIR /app
COPY code/ui/package.json code/ui/package-lock.json ./
RUN npm ci
COPY code/ui/ ./
# Default true for AWS Harbor builds (compose overrides when needed).
ARG VITE_USE_PROD_TARA_URL=true
RUN npm run build

FROM nginx:stable-alpine

ARG VITE_USE_PROD_TARA_URL=true
COPY --from=build /app/build /usr/share/nginx/html
COPY docker/ui/security-headers.conf /etc/nginx/security-headers.conf
COPY docker/ui/nginx.conf.template /etc/nginx/templates/default.conf.template
RUN if [ "$VITE_USE_PROD_TARA_URL" = "true" ]; then \
      sed -i '/location \/tara\//,/^[[:space:]]*}/d' /etc/nginx/templates/default.conf.template; \
      ! grep -q tara-mock /etc/nginx/templates/default.conf.template; \
    fi

# Exact redirect URI registered for this environment at TARA (RIA); must also be in TIM's
# allowed_redirect_uris. Empty = the UI falls back to <origin>/auth/callback.
ENV TARA_REDIRECT_URI=""

EXPOSE 80

CMD ["nginx", "-g", "daemon off;"]
