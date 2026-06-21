# 10 — Best Practices

> Hard-won patterns and anti-patterns from building production SaaS workspaces.

---

## Variable Naming Conventions

| Category | Pattern | Examples |
|----------|---------|----------|
| System-injected | Infrastructure context | `docker_host`, `project_name`, `domain`, `gateway_network_name` |
| Registry | Where images live | `harbor_url`, `harbor_project`, `tag` |
| Database | Connection details | `postgres_user`, `postgres_password`, `postgres_db` |
| Identity | Keycloak configuration | `keycloak_admin`, `keycloak_realm`, `keycloak_client_id_backend` |
| Application | App-specific config | `jwt_secret`, `mail_from`, `mail_user` |

**Rules:**
- Use `snake_case` for all Terraform variables
- Prefix with the service name for service-specific vars (`keycloak_*`, `postgres_*`)
- Never use abbreviations (`kc_admin` → `keycloak_admin`)
- Always add `description` — it becomes the form label in the Orders App
- Mark passwords/secrets with `sensitive = true`

---

## Container Naming

Production container names must be globally unique per Docker host. Use `var.project_name` as prefix:

```hcl
resource "docker_container" "backend" {
  name = "${var.project_name}-backend"
  # ...
}
```

This produces: `acme-exploration-backend`, `acme-mining-backend`, etc.

Traefik router names follow the same pattern:

```hcl
labels = {
  "traefik.http.routers.${var.project_name}-api.rule" = "Host(`${var.domain}`) && PathPrefix(`/api`)"
}
```

---

## Traefik Label Anatomy

Every routed service needs exactly these 4 labels:

```hcl
labels = {
  # 1. Enable this container for Traefik discovery
  "traefik.enable" = "true"

  # 2. Routing rule (host + optional path)
  "traefik.http.routers.${var.project_name}-svc.rule" = "Host(`${var.domain}`) && PathPrefix(`/path`)"

  # 3. Entrypoint (always websecure for HTTPS)
  "traefik.http.routers.${var.project_name}-svc.entrypoints" = "websecure"

  # 4. TLS configuration
  "traefik.http.routers.${var.project_name}-svc.tls" = "true"
  "traefik.http.routers.${var.project_name}-svc.tls.certresolver" = "myresolver"  # Production only

  # 5. Backend port (what port the container actually listens on)
  "traefik.http.services.${var.project_name}-svc.loadbalancer.server.port" = "8080"
}
```

### Router Priority

When multiple routers match the same host, Traefik uses the **longest matching rule** by default. If you need explicit control:

```hcl
# Keycloak: /auth/*  (high specificity, auto-high priority)
"traefik.http.routers.${var.project_name}-kc.rule" = "Host(`${var.domain}`) && PathPrefix(`/auth`)"

# Backend: /api/*  (high specificity)
"traefik.http.routers.${var.project_name}-api.rule" = "Host(`${var.domain}`) && PathPrefix(`/api`)"

# Frontend: catch-all (low specificity)
"traefik.http.routers.${var.project_name}-fe.rule" = "Host(`${var.domain}`)"
"traefik.http.routers.${var.project_name}-fe.priority" = "1"    # Explicit lowest priority
```

---

## Network Architecture

Every stack has exactly **two** networks:

```mermaid
graph TD
    subgraph GW ["gateway-network (external, shared with Traefik)"]
        GW_FE["frontend"]
        GW_BE["backend"]
        GW_KC["keycloak"]
    end

    subgraph INT ["${project_name}-internal (stack-private)"]
        INT_DB["db"]
        INT_KC["keycloak"]
        INT_BE["backend"]
        INT_FE["frontend"]
        INT_PROV["provisioner"]
    end

    GW_KC -.- INT_KC
    GW_BE -.- INT_BE
    GW_FE -.- INT_FE
```

**Rules:**
- The database is NEVER on the gateway network
- Services that Traefik routes to must be on BOTH networks
- Internal-only services (db, provisioner) are only on the internal network
- Network aliases define the DNS names containers use to find each other

---

## Lifecycle Blocks

Every container should have:

```hcl
lifecycle {
  ignore_changes = [image]
}
```

**Why?** The Deploy Engine updates images externally. Without this, `terraform plan` would show a diff every time, because the image digest changes after a pull.

---

## Healthchecks

Define healthchecks in Terraform, not in Dockerfiles:

```hcl
resource "docker_container" "db" {
  healthcheck {
    test         = ["CMD-SHELL", "pg_isready -U ${var.postgres_user}"]
    interval     = "10s"
    timeout      = "5s"
    retries      = 5
    start_period = "30s"
  }
}
```

**Why in Terraform?** Because healthcheck parameters may vary by deployment (staging vs production), and keeping them in the Terraform module makes them configurable.

---

## The Provisioner Pattern

The provisioner is a special container that runs Terraform **inside** a container to configure services like Keycloak:

```hcl
resource "docker_container" "provisioner" {
  name     = "${var.project_name}-provisioner"
  image    = docker_image.provisioner.image_id
  attach   = true      # ← Wait for it to finish
  must_run = false      # ← Don't restart after it exits

  volumes {
    volume_name    = docker_volume.terraform_state.name
    container_path = "/infra/state"
  }
}
```

**Key properties:**
- `attach = true` — Terraform waits for the container to exit before continuing
- `must_run = false` — The container is allowed to exit (it's a one-shot job)
- State volume — The provisioner's Terraform state persists across runs
- Separate provider — Uses `mrparkers/keycloak`, NOT `kreuzwerker/docker`

---

## Secret Handling

### In Terraform Variables

```hcl
variable "postgres_password" {
  description = "PostgreSQL password"
  type        = string
  sensitive   = true    # ← Never shown in logs or plan output
}
```

### In Docker Compose (Local)

```yaml
environment:
  POSTGRES_PASSWORD: ${POSTGRES_PASSWORD}    # From .env file
```

### In CI

```yaml
env:
  HARBOR_PASSWORD: ${{ secrets.HARBOR_PASSWORD }}
```

**Never:**
- Commit `.env` files
- Put real passwords in `.env.example`
- Print secrets in CI logs
- Use `default` values for sensitive variables

---

## Docker Compose ↔ Terraform Parity

Keep these in sync. When you change one, update the other:

| Compose (local) | Terraform (prod) |
|-----------------|-------------------|
| `services.backend.build` | `docker_image.backend` |
| `services.backend.environment` | `docker_container.backend.env` |
| `services.backend.networks` | `docker_container.backend.networks_advanced` |
| `services.backend.labels` | `docker_container.backend.labels` |
| `services.backend.depends_on` | Implicit via startup order / wait scripts |
| `volumes:` | `docker_volume` resources |
| `networks:` | `docker_network` + `data.docker_network` |

### Drift Detection

Periodically verify parity:

```bash
# Count services in each
echo "Compose services: $(docker compose config --services | wc -l)"
echo "Terraform containers: $(grep -c 'resource "docker_container"' main.tf)"

# Compare env var counts
docker compose config | grep -c "environment:" || true
grep -c 'env =' main.tf || true
```

---

## Commit Message Standards

Follow [Conventional Commits](https://www.conventionalcommits.org/):

```
<type>(<scope>): <description>

[optional body]

[optional footer(s)]
```

**Types that trigger releases:**
- `fix:` → PATCH bump (1.0.0 → 1.0.1)
- `feat:` → MINOR bump (1.0.0 → 1.1.0)
- `BREAKING CHANGE:` footer → MAJOR bump (1.0.0 → 2.0.0)

**Types that DON'T trigger releases:**
- `chore:`, `docs:`, `ci:`, `style:`, `refactor:`, `test:`

**Good examples:**
```bash
git commit -m "fix: correct keycloak hostname URL to use HTTPS"
git commit -m "feat: add email notification service"
git commit -m "feat: migrate to pure Terraform module

BREAKING CHANGE: sre.json has been replaced by variables.tf"
```

---

## Documentation Standards

Every workspace should have:

1. **README.md** (root) — What the product is, how to run it, architecture overview
2. **CHANGELOG.md** — Auto-generated by semantic-release
3. **docs/** — Additional documentation (like this guide)
4. **.env.example** — Template for environment variables
5. **Inline comments** — In `main.tf`, `variables.tf`, and complex Dockerfiles

### Variable Documentation

Every Terraform variable description should answer: "What value should I put here?"

```hcl
# ❌ Bad
variable "domain" {
  description = "Domain"
}

# ✅ Good
variable "domain" {
  description = "FQDN where the application will be accessible (e.g., exploration.automining.com.br)"
  type        = string
}
```

---

## Anti-Patterns to Avoid

| Anti-Pattern | Why It's Bad | Correct Pattern |
|-------------|-------------|-----------------|
| Host port bindings in compose | Port collisions between stacks | Use Traefik routing |
| `localhost:3000` in frontend config | Doesn't work in production | Use `https://${DOMAIN}/api` |
| Hardcoded image tags | Can't update independently | Use `var.tag` |
| Secrets in `.env.example` | Gets committed to git | Use placeholder values |
| `deploy.labels` in compose | Ignored by `docker compose up` | Use service-level `labels` |
| Database on gateway network | Security exposure | Internal network only |
| Missing `lifecycle { ignore_changes }` | Constant Terraform drift | Add to all containers |
| Provisioner with `must_run = true` | Restarts infinitely after exit | Use `must_run = false` |
| Single-layer OCI artifact | Can't extract variables separately | Use 2-layer (module + variables.json) |
| Manual `variables.json` | Drifts from actual variables | Generate with `terraform-config-inspect` |

---

## Performance Tips

1. **Multi-stage Docker builds** — Keep production images small
2. **Cache `terraform init` in provisioner** — Run `RUN terraform init` in Dockerfile
3. **Use `.dockerignore`** — Exclude `node_modules`, `.git`, `docs/` from build context
4. **Parallel image builds in CI** — Use matrix strategy or parallel steps
5. **Health check `start_period`** — Give containers time to initialize before checking

---

## 📋 Final Compliance Checklist

```
Architecture:
  [ ] Monorepo with git submodules
  [ ] Pure Terraform module (main.tf + variables.tf + versions.tf)
  [ ] Local DX mirrors production
  [ ] 3 CI/CD pipelines (version, images, stack)
  [ ] Zero-onboarding (clone → .env → start)

Terraform:
  [ ] kreuzwerker/docker ~> 3.0
  [ ] All variables have descriptions
  [ ] Sensitive variables marked
  [ ] Container names use ${var.project_name} prefix
  [ ] lifecycle { ignore_changes = [image] } on all containers
  [ ] Gateway + internal network topology

Docker:
  [ ] All images have required OCI labels
  [ ] No host port bindings (except Traefik locally)
  [ ] Frontend entrypoint generates runtime config
  [ ] nginx proxies to backend via Docker DNS alias

CI/CD:
  [ ] Conventional commits enforced
  [ ] Semantic Release configured
  [ ] All images dual-tagged (version + latest)
  [ ] OCI artifact has 2 layers with correct MIME types
  [ ] variables.json auto-generated

Documentation:
  [ ] README.md with architecture and run instructions
  [ ] .env.example with safe defaults
  [ ] Variable descriptions are user-friendly
  [ ] Troubleshooting guide available
```

---

**← Back to:** [README](README.md)
