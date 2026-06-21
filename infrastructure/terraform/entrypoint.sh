#!/bin/bash
# ------------------------------------------------------------------------------
# TEMPLATE_APP Keycloak Provisioner Entrypoint
# Waits for Keycloak readiness, then applies Terraform configuration.
# ------------------------------------------------------------------------------
set -euo pipefail

KEYCLOAK_URL="${KEYCLOAK_URL:?KEYCLOAK_URL is required}"
MAX_RETRIES="${MAX_RETRIES:-90}"
RETRY_INTERVAL="${RETRY_INTERVAL:-5}"

echo "=== TEMPLATE_APP Keycloak Provisioner ==="
echo "Keycloak URL: ${KEYCLOAK_URL}"

# ---------- Phase 1: Wait for TCP connectivity ----------
# Keycloak's DNS alias may not resolve immediately after container creation.
KC_HOST=$(echo "$KEYCLOAK_URL" | sed -E 's|https?://([^:/]+).*|\1|')
KC_PORT=$(echo "$KEYCLOAK_URL" | sed -E 's|.*:([0-9]+).*|\1|')
KC_PORT="${KC_PORT:-8080}"

echo "Phase 1: Waiting for TCP connectivity to ${KC_HOST}:${KC_PORT}..."
retries=0
until bash -c "echo > /dev/tcp/${KC_HOST}/${KC_PORT}" 2>/dev/null; do
  retries=$((retries + 1))
  if [ "$retries" -ge "$MAX_RETRIES" ]; then
    echo "ERROR: Cannot connect to ${KC_HOST}:${KC_PORT} after $((MAX_RETRIES * RETRY_INTERVAL))s"
    exit 1
  fi
  echo "  TCP attempt ${retries}/${MAX_RETRIES}..."
  sleep "$RETRY_INTERVAL"
done
echo "TCP connection established."

# ---------- Phase 2: Wait for Keycloak health endpoint ----------
echo "Phase 2: Waiting for Keycloak health endpoint..."
retries=0
until curl -sf --connect-timeout 5 --max-time 10 "${KEYCLOAK_URL}/health/ready" > /dev/null 2>&1; do
  retries=$((retries + 1))
  if [ "$retries" -ge "$MAX_RETRIES" ]; then
    echo "ERROR: Keycloak health check failed after $((MAX_RETRIES * RETRY_INTERVAL))s"
    echo "Last response:"
    curl -v --connect-timeout 5 --max-time 10 "${KEYCLOAK_URL}/health/ready" 2>&1 || true
    exit 1
  fi
  echo "  Health attempt ${retries}/${MAX_RETRIES}..."
  sleep "$RETRY_INTERVAL"
done
echo "Keycloak health endpoint is ready."

# ---------- Phase 3: Wait for Keycloak Admin API (master realm) ----------
# The health check can pass before realm endpoints are available.
echo "Phase 3: Waiting for Keycloak Admin API (master realm)..."
retries=0
until curl -sf --connect-timeout 5 --max-time 10 "${KEYCLOAK_URL}/realms/master" > /dev/null 2>&1; do
  retries=$((retries + 1))
  if [ "$retries" -ge "$MAX_RETRIES" ]; then
    echo "ERROR: Keycloak Admin API not available after $((MAX_RETRIES * RETRY_INTERVAL))s"
    echo "Last response:"
    curl -v --connect-timeout 5 --max-time 10 "${KEYCLOAK_URL}/realms/master" 2>&1 || true
    exit 1
  fi
  echo "  API attempt ${retries}/${MAX_RETRIES}..."
  sleep "$RETRY_INTERVAL"
done
echo "Keycloak Admin API is responsive."

# ---------- Phase 4: Verify admin authentication (token endpoint) ----------
# The realm metadata endpoint responds before the OIDC token endpoint is ready.
# The Terraform Keycloak provider's FIRST action is to obtain an admin token,
# so we must verify that works before handing off to terraform apply.
echo "Phase 4: Verifying admin token acquisition..."
retries=0
until curl -sf --connect-timeout 5 --max-time 10 \
  -d "client_id=admin-cli" \
  -d "username=${TF_VAR_keycloak_admin_user}" \
  -d "password=${TF_VAR_keycloak_admin_password}" \
  -d "grant_type=password" \
  "${KEYCLOAK_URL}/realms/master/protocol/openid-connect/token" > /dev/null 2>&1; do
  retries=$((retries + 1))
  if [ "$retries" -ge "$MAX_RETRIES" ]; then
    echo "ERROR: Cannot obtain admin token after $((MAX_RETRIES * RETRY_INTERVAL))s"
    echo "Last response:"
    curl -v --connect-timeout 5 --max-time 10 \
      -d "client_id=admin-cli" \
      -d "username=${TF_VAR_keycloak_admin_user}" \
      -d "password=${TF_VAR_keycloak_admin_password}" \
      -d "grant_type=password" \
      "${KEYCLOAK_URL}/realms/master/protocol/openid-connect/token" 2>&1 || true
    exit 1
  fi
  echo "  Token attempt ${retries}/${MAX_RETRIES}..."
  sleep "$RETRY_INTERVAL"
done
echo "Admin token acquired successfully. Keycloak is fully ready."

# Initialize Terraform with state volume
cd /workspace
terraform init -input=false

# Apply configuration
echo "Applying Terraform configuration..."
terraform apply -auto-approve -input=false

echo "=== TEMPLATE_APP Keycloak provisioning completed successfully ==="
