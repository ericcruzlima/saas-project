# 04 — Terraform Module (The Production Artifact)

> How to write `versions.tf`, `variables.tf`, and `main.tf` — the files that the Deploy Engine executes to create your stack in production.

---

## The Three Files

| File | Purpose | Analogy |
|------|---------|---------|
| `versions.tf` | Declares which Terraform providers you need | Like `package.json` dependencies |
| `variables.tf` | Defines every configurable input | Like the old `sre.json` + `.env.example` |
| `main.tf` | Defines all containers, networks, volumes | Like `docker-compose.yml` but in HCL |

All three live at the **workspace root** (not inside `infrastructure/`).

---

## File 1: `versions.tf`

```hcl
terraform {
  required_version = ">= 1.6"

  required_providers {
    docker = {
      source  = "kreuzwerker/docker"
      version = "~> 3.0"
    }
  }
}

provider "docker" {
  # The Deploy Engine provides the Docker socket.
  host = var.docker_host
}
```

**Key points:**
- Always pin the provider to a major version range (`~> 3.0`)
- The `docker_host` variable lets the Deploy Engine inject its socket path
- After creating this file, run `terraform init -backend=false` to generate `.terraform.lock.hcl` — **commit the lock file**

---

## File 2: `variables.tf` — The Contract

This file is the **most important one**. It replaces both `sre.json` and `.env.example`. The Orders App UI is generated **directly** from this file via `terraform-config-inspect`.

### Variable Categories

Organize your variables into clear sections:

```hcl
# =============================================================================
# Variable Definitions (The Contract)
# =============================================================================

# ---------------------------------------------------------------------------
# System-injected (provided by Deploy Engine — NOT shown in UI)
# ---------------------------------------------------------------------------

variable "docker_host" {
  type        = string
  description = "Docker daemon socket (injected by Deploy Engine)"
  default     = "unix:///var/run/docker.sock"
}

variable "project_name" {
  type        = string
  description = "Unique tenant/project identifier (injected by system)"
}

variable "domain" {
  type        = string
  description = "Deployment domain name (e.g. client.yourproduct.com)"
}

variable "gateway_network_name" {
  type        = string
  description = "Traefik discovery network name (injected by system)"
  default     = "gateway-network"
}
```

### Rules for Variables

| Rule | Why | Example |
|------|-----|---------|
| Every variable **MUST** have `description` | Becomes the UI label in Orders App | `description = "PostgreSQL password"` |
| Secrets **MUST** be `sensitive = true` | Orders App renders password inputs; logs are redacted | `sensitive = true` |
| System vars should have `default` | Engine provides them; default is fallback | `default = "gateway-network"` |
| User-required vars should have NO default | Forces the operator to supply a value | (no default line) |
| Optional vars should have a safe `default` | Pre-fills the form | `default = "postgres"` |

### Complete Example — Registry Variables

```hcl
# ---------------------------------------------------------------------------
# Registry / Images
# ---------------------------------------------------------------------------

variable "harbor_url" {
  type        = string
  description = "Harbor Container Registry URL"
  default     = "harbor.service.automining.com.br"
}

variable "harbor_project" {
  type        = string
  description = "Harbor project namespace"
  default     = "prod-public"
}

variable "tag" {
  type        = string
  description = "Docker image tag for all stack components"
  default     = "latest"
}
```

### Complete Example — Database Variables

```hcl
# ---------------------------------------------------------------------------
# Database
# ---------------------------------------------------------------------------

variable "postgres_user" {
  type        = string
  description = "PostgreSQL superuser name"
  default     = "postgres"
}

variable "postgres_password" {
  type        = string
  description = "PostgreSQL password (leave empty to auto-generate)"
  sensitive   = true
}

variable "postgres_db" {
  type        = string
  description = "PostgreSQL database name"
  default     = "yourdb"
}
```

### Complete Example — Secret Variables

```hcl
# ---------------------------------------------------------------------------
# Secrets
# ---------------------------------------------------------------------------

variable "jwt_secret" {
  type        = string
  description = "JWT signing secret (leave empty to auto-generate)"
  sensitive   = true
}

variable "keycloak_client_secret" {
  type        = string
  description = "Keycloak backend client secret (leave empty to auto-generate)"
  sensitive   = true
}

variable "mail_pass" {
  type        = string
  description = "SMTP authentication password"
  sensitive   = true
  default     = ""
}
```

---

## File 3: `main.tf` — The Stack Definition

### Structure

```hcl
# 1. Locals (computed values)
# 2. Networks
# 3. Volumes
# 4. Images (docker_image resources)
# 5. Containers (docker_container resources), in dependency order:
#    a. Database
#    b. Auth provider (Keycloak)
#    c. Backend
#    d. Frontend
#    e. Provisioner (init container)
```

### Section: Locals

Centralize image coordinates so they're easy to maintain:

```hcl
locals {
  img_db          = "${var.harbor_url}/${var.harbor_project}/yourproduct-db:${var.tag}"
  img_iam         = "${var.harbor_url}/${var.harbor_project}/yourproduct-iam:${var.tag}"
  img_backend     = "${var.harbor_url}/${var.harbor_project}/saas-yourproduct-backend:${var.tag}"
  img_frontend    = "${var.harbor_url}/${var.harbor_project}/saas-yourproduct-frontend:${var.tag}"
  img_provisioner = "${var.harbor_url}/${var.harbor_project}/yourproduct-provisioner:${var.tag}"
}
```

### Section: Networks

Every stack needs two networks:

```hcl
# Internal bridge — only stack containers can reach each other
resource "docker_network" "internal" {
  name = "${var.project_name}_internal"
}

# External gateway — Traefik discovers containers here
data "docker_network" "gateway" {
  name = var.gateway_network_name
}
```

**Why `data` for gateway?** The gateway network is created by the Deploy Engine's Traefik instance. Your module reads it, not creates it.

### Section: Volumes

```hcl
resource "docker_volume" "postgres_data" {
  name = "${var.project_name}_postgres_data"
}

resource "docker_volume" "terraform_state" {
  name = "${var.project_name}_terraform_state"
}
```

### Section: Images

```hcl
resource "docker_image" "db" {
  name         = local.img_db
  keep_locally = true
}

# Repeat for each image...
```

`keep_locally = true` prevents Terraform from deleting cached images on destroy.

### Section: Database Container

```hcl
resource "docker_container" "db" {
  name  = "${var.project_name}-db"
  image = docker_image.db.image_id

  env = [
    "POSTGRES_USER=${var.postgres_user}",
    "POSTGRES_PASSWORD=${var.postgres_password}",
    "POSTGRES_DB=${var.postgres_db}",
  ]

  volumes {
    volume_name    = docker_volume.postgres_data.name
    container_path = "/var/lib/postgresql/data"
  }

  healthcheck {
    test         = ["CMD-SHELL", "pg_isready -U ${var.postgres_user} -d ${var.postgres_db}"]
    interval     = "5s"
    timeout      = "5s"
    retries      = 5
    start_period = "10s"
  }

  labels {
    label = "com.docker.compose.project"
    value = var.project_name
  }

  networks_advanced {
    name    = docker_network.internal.id
    aliases = ["db"]
  }

  restart = "on-failure"

  lifecycle {
    ignore_changes = [image]
  }
}
```

**Critical details:**
- `aliases = ["db"]` — This sets the DNS hostname on the internal network. Other containers reach it as `db`.
- `healthcheck` — The Deploy Engine uses this to determine readiness.
- `lifecycle { ignore_changes = [image] }` — Prevents Terraform from recreating the container when the image tag resolves to a new digest.

### Section: Backend Container with Traefik Labels

```hcl
resource "docker_container" "backend" {
  name  = "${var.project_name}-backend"
  image = docker_image.backend.image_id

  env = [
    "PORT=8000",
    "DATABASE_URL=postgresql://${var.postgres_user}:${var.postgres_password}@db:5432/${var.postgres_db}?schema=app",
    "KEYCLOAK_URL=https://${var.domain}/auth",
    "KEYCLOAK_REALM=${var.keycloak_realm}",
    "KEYCLOAK_CLIENT_ID=${var.keycloak_client_id_backend}",
    "KEYCLOAK_CLIENT_SECRET=${var.keycloak_client_secret}",
    "JWT_SECRET=${var.jwt_secret}",
  ]

  # Startup command: wait for DB → run migrations → start app
  command = [
    "/bin/sh", "-c",
    "until nc -z db 5432; do echo 'Waiting for db...'; sleep 2; done; npx prisma migrate deploy && node dist/src/main"
  ]

  # --- Traefik routing labels ---
  labels {
    label = "traefik.enable"
    value = "true"
  }
  labels {
    label = "traefik.http.routers.backend-${var.project_name}.entrypoints"
    value = "websecure"
  }
  labels {
    label = "traefik.http.routers.backend-${var.project_name}.rule"
    value = "Host(`${var.domain}`) && PathPrefix(`/api`)"
  }
  labels {
    label = "traefik.http.services.backend-${var.project_name}.loadbalancer.server.port"
    value = "8000"
  }
  labels {
    label = "traefik.http.routers.backend-${var.project_name}.tls"
    value = "true"
  }
  labels {
    label = "traefik.http.routers.backend-${var.project_name}.tls.certresolver"
    value = "myresolver"
  }
  labels {
    label = "traefik.docker.network"
    value = var.gateway_network_name
  }

  # Must be on BOTH networks
  networks_advanced {
    name    = data.docker_network.gateway.id
    aliases = ["backend"]
  }
  networks_advanced {
    name    = docker_network.internal.id
    aliases = ["backend"]
  }

  restart = "on-failure"

  depends_on = [
    docker_container.db,
    docker_container.keycloak,
  ]

  lifecycle {
    ignore_changes = [image]
  }
}
```

### Traefik Label Anatomy

Every Traefik-routed container needs this label set:

| Label | Value | Purpose |
|-------|-------|---------|
| `traefik.enable` | `true` | Tells Traefik to route to this container |
| `traefik.http.routers.{name}.entrypoints` | `websecure` | HTTPS only |
| `traefik.http.routers.{name}.rule` | `Host(...)` | Domain + path matching |
| `traefik.http.services.{name}.loadbalancer.server.port` | `8000` | Container port |
| `traefik.http.routers.{name}.tls` | `true` | Enable TLS termination |
| `traefik.http.routers.{name}.tls.certresolver` | `myresolver` | Let's Encrypt resolver |
| `traefik.docker.network` | `gateway-network` | Network for Traefik ↔ container |

> ⚠️ The router/service name must be **unique across all tenants**. Always include `${var.project_name}` in the name.

### Section: Provisioner (Run-Once Init Container)

If your stack has a bootstrap step (e.g., Keycloak realm provisioning), model it as an `attach = true` container:

```hcl
resource "docker_container" "provisioner" {
  name  = "${var.project_name}-provisioner"
  image = docker_image.provisioner.image_id

  # Run-once: Terraform waits for this container to exit.
  attach   = true
  must_run = false

  working_dir = "/infra"

  env = [
    "TF_VAR_keycloak_url=https://${var.domain}/auth",
    "TF_VAR_keycloak_admin=${var.keycloak_admin}",
    "TF_VAR_keycloak_admin_password=${var.keycloak_admin_password}",
    "TF_VAR_realm_id=${var.keycloak_realm}",
    "TF_VAR_domain=${var.domain}",
    "TF_VAR_client_secret=${var.keycloak_client_secret}",
  ]

  volumes {
    volume_name    = docker_volume.terraform_state.name
    container_path = "/infra/state"
  }

  networks_advanced {
    name = data.docker_network.gateway.id
  }
  networks_advanced {
    name = docker_network.internal.id
  }

  depends_on = [docker_container.keycloak]
}
```

**Key:** `attach = true` + `must_run = false` makes Terraform:
1. Create and start the container
2. **Wait** for it to exit (blocking)
3. Not recreate it on subsequent `terraform apply` (it already ran)

---

## Docker Compose ↔ Terraform Mapping Reference

| Docker Compose | Terraform (kreuzwerker/docker) |
|---------------|-------------------------------|
| `image: myimage:tag` | `docker_image` + `docker_container.image` |
| `container_name: foo` | `docker_container.name` |
| `environment:` | `docker_container.env = [...]` |
| `volumes:` (named) | `docker_volume` + `docker_container.volumes {}` |
| `networks:` | `docker_network` + `docker_container.networks_advanced {}` |
| `depends_on:` | `docker_container.depends_on = [...]` |
| `healthcheck:` | `docker_container.healthcheck {}` |
| `command:` | `docker_container.command = [...]` |
| `restart: on-failure` | `docker_container.restart = "on-failure"` |
| `labels:` | `docker_container.labels {}` (one block per label) |
| `deploy.replicas` | N/A (1 container = 1 resource) |
| `external: true` (network) | `data "docker_network"` (read, not create) |
| `build:` | Not applicable — images are pre-built by CI |

---

## Validation

After writing all three files:

```bash
# Initialize provider
terraform init -backend=false

# Validate syntax and references
terraform validate

# Check for dangling var references
grep -oP 'var\.\w+' main.tf | sort -u > /tmp/used.txt
grep -oP 'variable "\w+"' variables.tf | sed 's/variable "//;s/"//' | sort -u > /tmp/declared.txt
diff /tmp/used.txt /tmp/declared.txt
```

The diff should show only variables used in `versions.tf` (like `docker_host`) as "only in declared" — never "only in used."

---

## 📋 Checklist

- [ ] `versions.tf` declares `kreuzwerker/docker ~> 3.0`
- [ ] `variables.tf` has every env var as a Terraform variable with `description`
- [ ] All secrets have `sensitive = true`
- [ ] `main.tf` defines all services with env, labels, networks, volumes
- [ ] Every container has `lifecycle { ignore_changes = [image] }`
- [ ] Every routed container has the full Traefik label set
- [ ] Provisioner uses `attach = true` + `must_run = false`
- [ ] Container DNS aliases match what services expect (e.g., `db`, `backend`, `keycloak`)
- [ ] `terraform validate` passes
- [ ] `.terraform.lock.hcl` is committed

---

**Next:** [05 — Docker Images](05-docker-images.md)
