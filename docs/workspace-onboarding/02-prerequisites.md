# 02 — Prerequisites

> Everything you need before you start building your SaaS workspace.

---

## 🧑‍💻 Skills Required

| Skill | Level | Why |
|-------|-------|-----|
| **Git** | Intermediate | Branching, submodules, rebasing, conventional commits |
| **Docker** | Intermediate | Multi-stage builds, compose, networks, volumes, labels, healthchecks |
| **Terraform (HCL)** | Beginner–Intermediate | Resources, variables, providers, data sources, lifecycle blocks |
| **GitHub Actions** | Beginner | Workflow YAML syntax, secrets, triggers, step outputs |
| **Bash scripting** | Beginner | Dev scripts for environment bootstrap |
| **Your app's stack** | Expert | You know how your frontend/backend run, connect, and configure |

> 💡 **Don't know Terraform?** That's OK. The `main.tf` in this guide is essentially a declarative list of Docker containers. If you can write a `docker-compose.yml`, you can write a Terraform module with the `kreuzwerker/docker` provider — the concepts map 1:1.

---

## 🛠️ Tools to Install

### On Your Development Machine

| Tool | Version | Purpose | Install |
|------|---------|---------|---------|
| **Docker Desktop** | Latest | Container runtime | [docker.com/desktop](https://www.docker.com/products/docker-desktop/) |
| **VS Code** | Latest | IDE + Dev Containers | [code.visualstudio.com](https://code.visualstudio.com/) |
| **Git** | ≥ 2.30 | Version control + submodules | `brew install git` / `apt install git` |
| **Terraform** | ≥ 1.6 | Module validation (local) | [terraform.io/downloads](https://www.terraform.io/downloads) |

### VS Code Extensions

| Extension | ID | Purpose |
|-----------|-----|---------|
| **Dev Containers** | `ms-vscode-remote.remote-containers` | Run workspace inside a container |
| **HashiCorp Terraform** | `hashicorp.terraform` | HCL syntax highlighting + validation |
| **Docker** | `ms-azuretools.vscode-docker` | Container management UI |

### CI Environment (GitHub Actions — installed automatically)

| Tool | Purpose | How Installed |
|------|---------|---------------|
| **Terraform** | Module validation | `hashicorp/setup-terraform@v3` action |
| **ORAS** | OCI artifact push | `oras-project/setup-oras@v1` action |
| **terraform-config-inspect** | Generate `variables.json` | `go install` in workflow |
| **Docker Buildx** | Multi-platform image builds | Pre-installed on `ubuntu-latest` |

---

## 🔑 Credentials & Secrets

### GitHub Repository Secrets

These must be configured in your workspace repo's **Settings → Secrets and variables → Actions**:

| Secret | Purpose | Where to Get It |
|--------|---------|-----------------|
| `HARBOR_ROBOT_USER` | Push images/artifacts to Harbor | Harbor project → Robot Accounts |
| `HARBOR_ROBOT_SECRET` | Robot account password | Generated when creating robot |
| `BOT_APP_ID` | GitHub App for automated commits | GitHub → Developer Settings → Apps |
| `BOT_APP_PRIVATE_KEY` | GitHub App private key (PEM) | Downloaded during App creation |

### Harbor Project Setup

Before your CI can push artifacts, you need a Harbor project:

1. Go to `harbor.service.automining.com.br`
2. Create or use project: `prod-public`
3. Create a **Robot Account** with push permissions to:
   - `prod-public/saas-{yourproduct}-*` (images)
   - `prod-public/saas-{yourproduct}-stack` (OCI artifact)
4. Save the robot username and secret as GitHub secrets

### GitHub App (for Semantic Release)

Semantic-release needs to push version commits and tags back to the repo. A personal access token would work but expires and is tied to an individual. A **GitHub App** is better:

1. Create a GitHub App in your org's Developer Settings
2. Grant permissions: `contents: write`, `pull_requests: write`, `metadata: read`
3. Install it on your workspace repository
4. Note the App ID and download the private key
5. Store as `BOT_APP_ID` and `BOT_APP_PRIVATE_KEY` secrets

---

## 📋 Pre-Flight Checklist

Before starting workspace construction, verify:

- [ ] **Docker Desktop** is running (`docker info` succeeds)
- [ ] **Git submodules** — your frontend and backend repos exist and are accessible
- [ ] **Harbor** — you can log in and push images manually:
  ```bash
  docker login harbor.service.automining.com.br -u <robot_user>
  ```
- [ ] **GitHub Secrets** — all 4 secrets are configured in the repo
- [ ] **Terraform** — installed locally (`terraform version` shows ≥ 1.6)
- [ ] **Submodule Dockerfiles** — your frontend and backend repos each have a production `Dockerfile`
- [ ] **Your app's env vars** — you have a complete list of every environment variable your frontend and backend consume at runtime

> 🔑 **That last point is critical.** The entire Terraform module is built around injecting the right environment variables into the right containers. Document every env var before you start writing HCL.

---

## 📝 Environment Variable Inventory Template

Before writing `variables.tf`, create an inventory of every environment variable your stack needs. Use this template:

| Variable | Consumed By | Required | Default | Sensitive | Description |
|----------|------------|----------|---------|-----------|-------------|
| `DATABASE_URL` | Backend | ✅ | — | ✅ | PostgreSQL connection string |
| `PORT` | Backend | ✅ | `8000` | ❌ | HTTP listen port |
| `API_URL` | Frontend | ✅ | — | ❌ | Backend API base URL |
| `KEYCLOAK_URL` | Both | ✅ | — | ❌ | Auth server URL |
| `KEYCLOAK_REALM` | Both | ✅ | `myrealm` | ❌ | Auth realm name |
| `JWT_SECRET` | Backend | ✅ | — | ✅ | Token signing key |
| `MAIL_USER` | Backend | ❌ | `""` | ❌ | SMTP username |
| `MAIL_PASS` | Backend | ❌ | `""` | ✅ | SMTP password |
| ... | ... | ... | ... | ... | ... |

This inventory becomes the basis for both `variables.tf` (Terraform contract) and the `environment` blocks in `main.tf` (container env injection).

---

## 🗂️ Gather Your Submodule Artifacts

For each submodule (frontend, backend), you need to know:

### Frontend
- [ ] **Dockerfile**: Where is it? Multi-stage? Final base image?
- [ ] **Entrypoint script**: Does it generate runtime config (like `config.json`)? What env vars does it read?
- [ ] **Nginx config**: Does it proxy API calls (e.g., `/api/` → `http://backend:8000`)? What upstream hostname does it expect?
- [ ] **Build command**: `yarn build`? `npm run build`? Output directory?
- [ ] **Exposed port**: Usually `80` (nginx)
- [ ] **Runtime env vars**: Listed in `.env.example` or `entrypoint.sh`

### Backend
- [ ] **Dockerfile**: Multi-stage? What build tools (Prisma, TypeORM)?
- [ ] **Startup command**: Does it run migrations? Start sidecars? Wait for DB?
- [ ] **Auth integration**: How does it connect to Keycloak/Auth0? What env vars?
- [ ] **Database**: PostgreSQL? MongoDB? What connection string format?
- [ ] **Exposed port**: Usually `8000` or `3000`
- [ ] **Runtime env vars**: Listed in `.env.example`

### Infrastructure Services
- [ ] **Database**: PostgreSQL version? Extensions needed (PostGIS, uuid-ossp)?
- [ ] **Auth provider**: Keycloak? Auth0? What version?
- [ ] **Other services**: Redis? RabbitMQ? Elasticsearch?

---

**Next:** [03 — Repository Setup](03-repository-setup.md)
