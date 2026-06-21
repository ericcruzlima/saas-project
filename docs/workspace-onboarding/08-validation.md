# 08 — Validation

> A comprehensive testing and verification guide — from local sanity checks to production readiness gates.

---

## Level 1: Terraform Module Validation

Run these from the workspace root before committing:

### Syntax & Provider Check

```bash
# Initialize providers (downloads kreuzwerker/docker)
terraform init

# Validate HCL syntax and internal consistency
terraform validate
```

Expected output:
```
Success! The configuration is valid.
```

### Variable Coverage Audit

Every `var.*` reference in `main.tf` must have a corresponding declaration in `variables.tf`:

```bash
# Extract all var references from main.tf
grep -oP 'var\.\w+' main.tf | sort -u > /tmp/used_vars.txt

# Extract all declared variables from variables.tf
grep -oP 'variable "\K\w+' variables.tf | sort -u > /tmp/declared_vars.txt

# Check for undeclared variables
comm -23 /tmp/used_vars.txt /tmp/declared_vars.txt
```

If the `comm` output is empty, all references are satisfied. Any output indicates an undeclared variable.

### Description Completeness

The Orders App UI renders variable descriptions as form labels. Every variable must have one:

```bash
# Count variables vs descriptions
VARS=$(grep -c 'variable "' variables.tf)
DESCS=$(grep -c 'description' variables.tf)
echo "Variables: $VARS, Descriptions: $DESCS"

# They should be equal
[ "$VARS" -eq "$DESCS" ] && echo "✅ All variables have descriptions" || echo "❌ Missing descriptions"
```

### Sensitive Variable Audit

All passwords and secrets must be marked `sensitive = true`:

```bash
# List variables that look like secrets but aren't marked sensitive
grep -B5 'password\|secret\|token' variables.tf | grep -A5 'variable "' | grep -L 'sensitive'
```

---

## Level 2: Docker Image Builds

Verify all images build successfully:

```bash
# Build all images (no push)
docker compose build

# Verify image labels
for img in $(docker compose config --images); do
  echo "=== $img ==="
  docker inspect "$img" --format='{{json .Config.Labels}}' | jq .
done
```

Expected: Every image has `com.automining.title`, `com.automining.description`, `com.automining.category`.

---

## Level 3: Local Stack Smoke Test

### Start the Stack

```bash
bash .vscode/scripts/dev_start.sh
```

### Wait for Health

```bash
# Wait up to 60 seconds for all containers to be healthy/running
timeout=60
elapsed=0
while [ $elapsed -lt $timeout ]; do
  RUNNING=$(docker compose ps --format json | jq -r '.State' | grep -c 'running' || true)
  TOTAL=$(docker compose ps --format json | jq -r '.State' | wc -l)
  echo "[$elapsed s] Running: $RUNNING / $TOTAL"
  [ "$RUNNING" -eq "$TOTAL" ] && break
  sleep 5
  elapsed=$((elapsed + 5))
done
```

### Endpoint Verification

```bash
echo "=== Frontend ==="
curl -sk -o /dev/null -w "HTTP %{http_code}\n" https://dev.localhost

echo "=== Backend API ==="
curl -sk -o /dev/null -w "HTTP %{http_code}\n" https://dev.localhost/api

echo "=== Keycloak ==="
curl -sk -o /dev/null -w "HTTP %{http_code}\n" https://dev.localhost/auth

echo "=== Traefik Dashboard ==="
curl -s -o /dev/null -w "HTTP %{http_code}\n" http://localhost:8080/api/overview
```

Expected results:

| Endpoint | Expected Code | Notes |
|----------|--------------|-------|
| Frontend | 200 | Returns HTML |
| Backend API | 200 or 401 | 401 if auth required |
| Keycloak | 200 or 302 | Redirects to admin console |
| Traefik | 200 | JSON dashboard data |

### Bearer Token Test (Full Auth Flow)

```bash
# Get a token from Keycloak
TOKEN=$(curl -sk -X POST \
  "https://dev.localhost/auth/realms/${KEYCLOAK_REALM}/protocol/openid-connect/token" \
  -H "Content-Type: application/x-www-form-urlencoded" \
  -d "grant_type=client_credentials" \
  -d "client_id=${KEYCLOAK_CLIENT_ID_BACKEND}" \
  -d "client_secret=${KEYCLOAK_CLIENT_SECRET}" | jq -r '.access_token')

echo "Token: ${TOKEN:0:20}..."

# Call a protected API endpoint
curl -sk -H "Authorization: Bearer $TOKEN" https://dev.localhost/api/health
```

### Log Inspection

```bash
# Check for errors in all containers
docker compose logs --tail=20 | grep -iE 'error|fatal|exception|panic'

# Check specific container logs
docker compose logs db --tail=10
docker compose logs keycloak --tail=10
docker compose logs backend --tail=10
docker compose logs frontend --tail=10
```

---

## Level 4: Fresh Clone Test

The ultimate validation — can someone clone and run in 5 minutes?

```bash
# Simulate a fresh clone
cd /tmp
git clone --recurse-submodules <your-repo-url> fresh-test
cd fresh-test

# Setup
cp .env.example .env

# Start
bash .vscode/scripts/dev_start.sh

# Verify (after ~30 seconds)
curl -sk https://dev.localhost
```

If this fails, the workspace is not compliant. Common reasons:
- Missing submodule initialization
- `.env.example` missing required variables
- Hardcoded paths or secrets
- Missing `docker network create public_gateway`

---

## Level 5: CI Pipeline Validation

### Pre-Push Checklist

Before pushing to main:

```bash
# 1. Terraform validates
terraform init && terraform validate

# 2. All images build
docker compose build

# 3. Conventional commit format
git log --oneline -1    # Should match: type(scope): description

# 4. No secrets in code
grep -rn 'password\|secret\|token' . \
  --include='*.tf' --include='*.yml' --include='*.json' \
  | grep -v '.env' \
  | grep -v 'variable "' \
  | grep -v 'sensitive' \
  | grep -v 'secrets\.' \
  | grep -v 'node_modules'
```

### Post-Push Verification

After pushing and CI completes:

1. **Check GitHub Actions** — All 3 workflows should succeed
2. **Check GitHub Releases** — New version tag created
3. **Check Harbor** — Navigate to `harbor.service.automining.com.br`:
   - All 5 image repos should have the new tag
   - `saas-yourproduct-stack` OCI artifact should have the new tag
4. **Verify OCI artifact** — Pull and inspect:

```bash
# Login to Harbor
echo "$HARBOR_PASSWORD" | oras login harbor.service.automining.com.br -u "$HARBOR_USER" --password-stdin

# Pull the stack artifact
mkdir /tmp/stack-test && cd /tmp/stack-test
oras pull harbor.service.automining.com.br/prod-public/saas-yourproduct-stack:latest

# Verify contents
ls -la
# Should show: module.tar.gz  variables.json

# Inspect variables.json
cat variables.json | jq 'keys'

# Extract and verify Terraform files
tar -xzf module.tar.gz
terraform init -backend=false
terraform validate
```

---

## Level 6: Production Readiness Gate

Before declaring the workspace production-ready, verify:

| Gate | Check | Command |
|------|-------|---------|
| Terraform valid | `terraform validate` passes | `terraform init && terraform validate` |
| All vars described | Every variable has `description` | See Level 1 audit |
| Secrets marked | All passwords have `sensitive = true` | See Level 1 audit |
| Images labeled | All images have required labels | `docker inspect` |
| CI passes | All 3 workflows green | GitHub Actions UI |
| Harbor populated | 5 images + 1 OCI artifact | Harbor UI |
| Fresh clone works | Clone → env → start → curl | Level 4 test |
| Docs complete | README explains the workspace | Review README.md |

---

## 📋 Master Validation Checklist

```
Local:
  [ ] terraform init        → Success
  [ ] terraform validate    → "The configuration is valid"
  [ ] Variable audit        → All var.* references resolved
  [ ] docker compose build  → All 5 images build
  [ ] dev_start.sh          → Stack starts without errors
  [ ] curl frontend         → HTTP 200
  [ ] curl backend          → HTTP 200/401
  [ ] curl keycloak         → HTTP 200/302
  [ ] Bearer token flow     → Token obtained, API responds
  [ ] Fresh clone test      → Works from /tmp

CI:
  [ ] ci.yml                → Creates release
  [ ] deploy-infra.yml      → All images pushed to Harbor
  [ ] publish-stack.yml     → OCI artifact in Harbor
  [ ] ORAS pull + validate  → Module valid after extraction
```

---

**Next:** [09 — Troubleshooting](09-troubleshooting.md)
