#!/bin/bash
# =============================================================================
# TEMPLATE_APP — Local Development Stop Script
# Stops the TEMPLATE_APP stack and optionally the Traefik gateway.
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"

cd "$PROJECT_ROOT"

echo "=== Stopping TEMPLATE_APP Stack ==="

# Stop the compose stack
docker compose down

# Optionally stop Traefik gateway
if [ "${1:-}" = "--all" ]; then
  echo "Stopping Traefik gateway..."
  docker rm -f traefik-gateway 2>/dev/null || true
  echo "Removing public_gateway network..."
  docker network rm public_gateway 2>/dev/null || true
fi

echo "=== TEMPLATE_APP stopped ==="
echo ""
echo "Tip: Use '--all' flag to also stop Traefik and remove the gateway network."
echo "Tip: Use 'docker compose down -v' to also delete data volumes."
