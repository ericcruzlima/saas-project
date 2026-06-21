# ------------------------------------------------------------------------------
# Traefik — Local Development HTTPS Gateway
# Provides TLS termination with self-signed certificates for dev.localhost
# ------------------------------------------------------------------------------
FROM traefik:v3.0

LABEL com.automining.title="template-app-traefik-dev"
LABEL com.automining.description="Local development Traefik gateway for Template App"
LABEL com.automining.category="infrastructure"

COPY traefik.yml /etc/traefik/traefik.yml
COPY dynamic.yml /etc/traefik/dynamic.yml
