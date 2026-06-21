# Template SaaS Workspace

> 🧬 **This is a template repository.** Click **"Use this template"** on GitHub to create a new project.

Harbor-centric, Terraform-based deployment template for SaaS applications.

## 🚀 Creating a New Project from This Template

### 1. Use this template on GitHub

Click **"Use this template" → "Create a new repository"** on the GitHub UI.
Name it something like `client-x-saas` under your org.

### 2. Clone and initialize

```bash
# Clone your new repo (NOT this template)
git clone https://github.com/automining-br/<your-project>-saas.git
cd <your-project>-saas

# Run the one-time bootstrap script
./init-project.sh --prefix <your-project>

# Example:
./init-project.sh --prefix client-x
```

This will:
- Create `automining-br/<your-project>-frontend` from `template-app-frontend`
- Create `automining-br/<your-project>-backend` from `template-app-backend`
- Create `automining-br/<your-project>-orchestrator` from `template-app-orchestrator`
- Rewrite `.gitmodules` to point to your new repos
- Update CI workflows, image names, and project references
- Commit and push the fully wired result
- Self-destruct the init script (it's only needed once)

After initialization, you have a **fully independent monorepo** with its own submodule repos — no connection back to the templates.

## Architecture

```
<project>-saas/
├── init-project.sh                  # One-time bootstrap (removed after init)
├── main.tf                          # Production artifact (kreuzwerker/docker)
├── variables.tf                     # Config contract (→ Orders App form)
├── versions.tf                      # Provider declarations
├── docker-compose.yml               # Local development only
├── .env.example                     # Local dev defaults
├── package.json                     # semantic-release
├── .releaserc.json                  # Release configuration
│
├── frontend/                        # Git submodule → <project>-frontend (Angular)
├── backend/                         # Git submodule → <project>-backend (Spring Boot)
│
├── infrastructure/
│   ├── orchestrator/                # Git submodule → <project>-orchestrator (Camunda)
│   ├── postgres/                    # PostgreSQL + PostGIS (Dockerfile + init.sql)
│   ├── keycloak/                    # Keycloak IAM (Dockerfile)
│   ├── terraform/                   # Keycloak provisioner (Terraform + mrparkers/keycloak)
│   └── traefik/                     # Local HTTPS gateway (Traefik config)
│
├── .github/workflows/
│   ├── ci.yml                       # semantic-release → version tag
│   ├── deploy-infra.yml             # Build & push Docker images to Harbor
│   ├── publish-stack-terraform.yml  # Validate & push OCI artifact to Harbor
│   └── sync-submodules.yml          # Daily auto-bump submodules
│
└── .vscode/
    ├── tasks.json                   # VS Code dev tasks
    └── scripts/
        ├── dev_start.sh             # Start local environment
        └── dev_stop.sh              # Stop local environment
```

## Stack Components

| Service | Image | Port | Path |
|---------|-------|------|------|
| **PostgreSQL + PostGIS** | `<prefix>-db` | 5432 | — (internal) |
| **Keycloak** | `<prefix>-iam` | 8080 | `/auth` |
| **Backend** (Spring Boot) | `<prefix>-backend` | 8080 | `/api` |
| **Frontend** (Angular) | `<prefix>-frontend` | 80 | `/` |
| **Orchestrator** (Camunda) | `<prefix>-orchestrator` | 8081 | `/orchestrator/api`, `/camunda` |
| **Provisioner** (Terraform) | `<prefix>-provisioner` | — | One-shot |

## Quick Start — Local Development

```bash
# 1. Clone with submodules
git clone --recurse-submodules https://github.com/automining-br/<your-project>-saas.git
cd <your-project>-saas

# 2. Copy environment file
cp .env.example .env

# 3. Start everything
bash .vscode/scripts/dev_start.sh

# 4. Open in browser
#    Frontend:  https://dev.localhost
#    Keycloak:  https://dev.localhost/auth
#    Backend:   https://dev.localhost/api
#    Camunda:   https://dev.localhost/camunda
#    Traefik:   http://localhost:8080
```

## Production Deployment

Production deployments are handled by the **Deploy Engine**:

1. CI creates a version tag via semantic-release
2. Docker images are built and pushed to Harbor (`harbor.service.automining.com.br/prod-public/`)
3. The Terraform module is packaged as an OCI artifact and pushed to Harbor
4. The Deploy Engine pulls the artifact, renders `variables.tf` as a UI form
5. Operator fills in values → Deploy Engine runs `terraform apply`

## Configuration

All configuration is via Terraform variables (see `variables.tf`):

| Variable | Description | Required |
|----------|-------------|----------|
| `project_name` | Container name prefix | ✅ |
| `domain` | Public domain | ✅ |
| `postgres_password` | Database password | ✅ |
| `keycloak_admin_password` | Keycloak admin password | ✅ |
| `keycloak_camunda_client_secret` | Camunda-Keycloak secret | ✅ |
| `keycloak_backend_client_secret` | Backend-Keycloak secret | ✅ |
| `ms_tenant_id` | Azure AD Tenant ID | Optional |
| `ms_client_id` | Azure AD Client ID | Optional |
| `ms_client_secret` | Azure AD Client Secret | Optional |

## Development

### Conventional Commits

This repo uses [Conventional Commits](https://www.conventionalcommits.org/) for automatic versioning:

```bash
feat: add new dashboard widget        # → minor version bump
fix: correct polygon rendering        # → patch version bump
feat!: redesign auth flow             # → major version bump
```

### Submodules

```bash
# Update all submodules to latest
git submodule update --remote --merge

# Work with a specific submodule
cd frontend && git pull origin main
```

> ⚠️ **Top Directive:** Never commit changes directly to submodule repositories from this workspace. All architecture changes happen in the top-level monorepo only.

## Template Maintenance

If you need to update the templates themselves (not a project generated from them):

| Template Repo | Purpose |
|---|---|
| `template-saas` | This monorepo scaffold (CI/CD, Docker, Terraform, DX) |
| `template-app-frontend` | Angular frontend application |
| `template-app-backend` | Spring Boot backend API |
| `template-app-orchestrator` | Camunda BPM orchestrator |

Changes to templates do **not** propagate to projects already generated from them.

## License

Proprietary — All rights reserved.
