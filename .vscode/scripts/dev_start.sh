#!/bin/bash
# =============================================================================
# TEMPLATE_APP — Local Development Start Script
# Creates the external gateway network and starts the full stack.
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"

cd "$PROJECT_ROOT"

echo "=== TEMPLATE_APP Local Development ==="

# Ensure git hooks are configured
git config core.hooksPath .githooks 2>/dev/null

# Sync submodules to latest
echo "Syncing submodules to latest..."
git submodule update --init --recursive --remote --quiet

# Ensure .env exists
if [ ! -f .env ]; then
  echo "Creating .env from .env.example..."
  cp .env.example .env
  echo "  → Edit .env if you need custom values."
fi

# Create the external gateway network if it doesn't exist
if ! docker network inspect public_gateway >/dev/null 2>&1; then
  echo "Creating external network: public_gateway..."
  docker network create public_gateway
fi

# Start Traefik gateway (if not already running)
if ! docker ps --format '{{.Names}}' | grep -q '^traefik-gateway$'; then
  echo "Starting Traefik gateway..."
  docker run -d \
    --name traefik-gateway \
    --network public_gateway \
    -p 80:80 \
    -p 443:443 \
    -p 8080:8080 \
    -v /var/run/docker.sock:/var/run/docker.sock:ro \
    -v "$PROJECT_ROOT/infrastructure/traefik/traefik.yml:/etc/traefik/traefik.yml:ro" \
    -v "$PROJECT_ROOT/infrastructure/traefik/dynamic.yml:/etc/traefik/dynamic.yml:ro" \
    --restart unless-stopped \
    traefik:v3.0
  echo "  → Traefik dashboard: http://localhost:8080"
fi

# Start the TEMPLATE_APP stack
echo "Starting TEMPLATE_APP stack..."
docker compose up -d --build

echo ""
echo "=== TEMPLATE_APP is starting ==="
echo "  Frontend:     https://dev.localhost"
echo "  Keycloak:     https://dev.localhost/auth"
echo "  Backend API:  https://dev.localhost/api"
echo "  Camunda:      https://dev.localhost/camunda"
echo ""
echo "  Traefik:      http://localhost:8080"
echo ""
echo "Run 'docker compose logs -f' to watch startup progress."
