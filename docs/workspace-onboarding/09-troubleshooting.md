# 09 — Troubleshooting

> Solutions to the most common issues encountered when building, running, and deploying a SaaS workspace.

---

## Quick Diagnostic Commands

Before diving into specific issues, gather context:

```bash
# Container status
docker compose ps

# Recent logs (all services)
docker compose logs --tail=30

# Traefik routers (are services registered?)
curl -s http://localhost:8080/api/http/routers | jq '.[].name'

# Network connectivity
docker network inspect public_gateway --format '{{range .Containers}}{{.Name}} {{end}}'

# Terraform state
terraform validate
```

---

## Issue Reference Table

| Symptom | Likely Cause | Section |
|---------|-------------|---------|
| `terraform validate` fails | Missing variable, provider issue | [TF-1](#tf-1-terraform-validate-fails) |
| `Error: No matching provider` | Provider not declared in versions.tf | [TF-2](#tf-2-provider-not-found) |
| Container exits immediately | Entrypoint/command error | [DC-1](#dc-1-container-exits-immediately) |
| `502 Bad Gateway` | Upstream container not on gateway network | [TR-1](#tr-1-502-bad-gateway) |
| `404 Not Found` from Traefik | Labels misconfigured | [TR-2](#tr-2-404-not-found) |
| `400 Bad Request` from Keycloak | HTTPS/hostname mismatch | [KC-1](#kc-1-400-bad-request) |
| Keycloak `redirect_uri` error | Wrong client redirect URIs | [KC-2](#kc-2-redirect-uri-mismatch) |
| `x509: certificate signed by unknown authority` | Self-signed cert not trusted | [TLS-1](#tls-1-x509-certificate-error) |
| nginx `502 Bad Gateway` | Backend DNS alias missing | [NG-1](#ng-1-nginx-502-to-backend) |
| Database connection refused | DB not ready or wrong credentials | [DB-1](#db-1-database-connection-refused) |
| Submodule directory empty | Submodule not initialized | [GIT-1](#git-1-empty-submodule-directory) |
| `ORAS push` fails | Login expired or wrong artifact ref | [CI-1](#ci-1-oras-push-fails) |
| Semantic Release skips | Commit message format wrong | [CI-2](#ci-2-semantic-release-no-release) |

---

## Terraform Issues

### TF-1: `terraform validate` Fails

**Symptom:**
```
Error: Reference to undeclared input variable
  on main.tf line 42: var.some_variable
```

**Cause:** `main.tf` references a variable not declared in `variables.tf`.

**Fix:**
```bash
# Find all referenced variables
grep -oP 'var\.\w+' main.tf | sort -u

# Find all declared variables
grep -oP 'variable "\K\w+' variables.tf | sort -u

# Add the missing declaration to variables.tf
```

---

### TF-2: Provider Not Found

**Symptom:**
```
Error: Failed to query available provider packages
  Could not retrieve the list of available versions for provider hashicorp/docker
```

**Cause:** Using the wrong provider. The Docker provider is by `kreuzwerker`, not `hashicorp`.

**Fix:** Ensure `versions.tf` has:
```hcl
terraform {
  required_providers {
    docker = {
      source  = "kreuzwerker/docker"
      version = "~> 3.0"
    }
  }
}
```

Then run `terraform init` to re-download.

---

## Docker Compose Issues

### DC-1: Container Exits Immediately

**Symptom:** `docker compose ps` shows a container as `exited (1)`.

**Debug:**
```bash
docker compose logs <service-name> --tail=50
```

**Common causes:**

| Log Message | Fix |
|-------------|-----|
| `exec: "entrypoint.sh": permission denied` | `chmod +x entrypoint.sh` in Dockerfile |
| `nc: command not found` | Add `RUN apk add netcat-openbsd` to Dockerfile |
| `FATAL: password authentication failed` | Check POSTGRES_USER/PASSWORD match between db and keycloak |
| `Error: Cannot find module` | Verify `COPY` paths in Dockerfile multi-stage build |

---

## Traefik Issues

### TR-1: 502 Bad Gateway

**Symptom:** `curl -k https://dev.localhost` returns `502 Bad Gateway`.

**Cause:** The service container is not on the `public_gateway` network, so Traefik can't reach it.

**Debug:**
```bash
# Check if service is on the gateway network
docker network inspect public_gateway --format '{{range .Containers}}{{.Name}} {{end}}'

# Should list: traefik-local, keycloak, backend, frontend
```

**Fix:** Ensure the service has both networks in `docker-compose.yml`:
```yaml
networks:
  default:
    aliases:
      - myservice
  public_gateway: {}
```

---

### TR-2: 404 Not Found

**Symptom:** `curl -k https://dev.localhost/api` returns Traefik's `404 page not found`.

**Cause 1: Labels under `deploy` instead of at service level**

```yaml
# ❌ WRONG — docker compose up ignores deploy.labels
services:
  backend:
    deploy:
      labels:
        - "traefik.enable=true"

# ✅ CORRECT — labels at service level
services:
  backend:
    labels:
      - "traefik.enable=true"
```

**Cause 2: Traefik provider network mismatch**

Check `infrastructure/traefik/traefik.yml`:
```yaml
providers:
  docker:
    network: public_gateway    # Must match docker-compose.yml external network name
```

**Debug:**
```bash
# List all registered routers
curl -s http://localhost:8080/api/http/routers | jq '.[].rule'
```

If your service doesn't appear, the labels are not being picked up.

---

## Keycloak Issues

### KC-1: 400 Bad Request

**Symptom:** Keycloak returns `400 Bad Request` or `HTTPS required`.

**Cause:** `KC_HOSTNAME_URL` uses `http://` but the request arrives via HTTPS (through Traefik).

**Fix:**
```yaml
# ❌ WRONG
KC_HOSTNAME_URL: http://dev.localhost/auth

# ✅ CORRECT
KC_HOSTNAME_URL: https://dev.localhost/auth
```

Also ensure `KC_PROXY: edge` is set (tells Keycloak TLS is terminated by the proxy).

---

### KC-2: Redirect URI Mismatch

**Symptom:** `Invalid redirect_uri` error when logging in.

**Cause:** The Keycloak client's allowed redirect URIs don't include the current URL.

**Fix:** In Keycloak admin console (or via the provisioner Terraform):
- Add `https://dev.localhost/*` to the client's valid redirect URIs
- Add `https://dev.localhost` to web origins

---

## TLS Issues

### TLS-1: x509 Certificate Error

**Symptom:**
```
x509: certificate signed by unknown authority
```

**Context:** This happens when one container makes an HTTPS call to another via Traefik using the self-signed certificate.

**Fix for the provisioner (Terraform):**
```hcl
provider "keycloak" {
  url                      = "https://dev.localhost"
  client_id                = "admin-cli"
  username                 = var.keycloak_admin
  password                 = var.keycloak_admin_password
  tls_insecure_skip_verify = true    # ← Accept self-signed certs
}
```

**Fix for curl:**
```bash
curl -k https://dev.localhost    # -k skips certificate verification
```

**Fix for Node.js (development only):**
```bash
NODE_TLS_REJECT_UNAUTHORIZED=0 node app.js
```

> ⚠️ Never use these workarounds in production. Production uses real certificates from Let's Encrypt.

---

## Nginx Issues

### NG-1: nginx 502 to Backend

**Symptom:** Frontend loads but API calls return 502.

**Cause:** nginx's `proxy_pass http://backend:8000` can't resolve `backend`.

**Debug:**
```bash
# Exec into the frontend container
docker compose exec frontend sh

# Try to resolve the backend hostname
nslookup backend    # or: getent hosts backend
```

**Fix:** Ensure the backend service has a network alias matching what nginx expects:
```yaml
backend:
  networks:
    default:
      aliases:
        - backend    # ← This must match nginx proxy_pass
```

---

## Database Issues

### DB-1: Database Connection Refused

**Symptom:** Backend or Keycloak logs show `connection refused` to port 5432.

**Cause 1:** The database isn't ready yet. Add a `depends_on` with healthcheck:
```yaml
backend:
  depends_on:
    db:
      condition: service_healthy
```

**Cause 2:** Wrong network alias. Ensure the db service has:
```yaml
db:
  networks:
    default:
      aliases:
        - db    # Other containers connect to this name
```

**Cause 3:** Credential mismatch. Verify that `POSTGRES_USER` and `POSTGRES_PASSWORD` are the same in the db service and all consumers.

---

## Git / Submodule Issues

### GIT-1: Empty Submodule Directory

**Symptom:** `ls yourproduct-backend/` shows nothing.

**Fix:**
```bash
git submodule update --init --recursive
```

For CI, always clone with:
```yaml
- uses: actions/checkout@v4
  with:
    submodules: true
```

---

## CI Issues

### CI-1: ORAS Push Fails

**Symptom:**
```
Error: failed to push: unauthorized
```

**Fix:**
1. Verify `HARBOR_USER` and `HARBOR_PASSWORD` secrets are set in GitHub
2. Verify the Harbor robot account has push permission to the project
3. Check if the login step ran successfully before the push step

---

### CI-2: Semantic Release — No Release Created

**Symptom:** CI runs but no new version is created.

**Cause:** Commit message doesn't match conventional commit format.

```bash
# ❌ These won't trigger a release
git commit -m "updated stuff"
git commit -m "chore: update docs"

# ✅ These will trigger a release
git commit -m "fix: correct database connection"    # → PATCH
git commit -m "feat: add new endpoint"              # → MINOR
```

---

## Nuclear Options

When nothing else works:

```bash
# Full reset — destroy everything and start fresh
docker compose down -v            # Remove containers AND volumes
docker rm -f traefik-local        # Remove Traefik
docker network rm public_gateway  # Remove network
docker system prune -af           # Remove all unused images

# Rebuild from scratch
docker network create public_gateway
bash .vscode/scripts/dev_start.sh
```

> ⚠️ `docker compose down -v` destroys database data. Only use this as a last resort.

---

**Next:** [10 — Best Practices](10-best-practices.md)
