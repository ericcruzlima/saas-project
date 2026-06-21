# 03 — Repository Setup

> Creating the monorepo, adding submodules, establishing the directory structure, and configuring foundational files.

---

## Step 1: Create the GitHub Repository

```bash
# Create the workspace repo on GitHub, then clone it:
git clone git@github.com:your-org/saas-yourproduct-workspace.git
cd saas-yourproduct-workspace
```

---

## Step 2: Add Git Submodules

```bash
# Add your frontend (adjust URL and folder name)
git submodule add git@github.com:your-org/saas-yourproduct-frontend.git yourproduct-frontend

# Add your backend
git submodule add git@github.com:your-org/saas-yourproduct-backend.git yourproduct-backend

# Verify
cat .gitmodules
```

The resulting `.gitmodules` should look like:
```ini
[submodule "yourproduct-frontend"]
	path = yourproduct-frontend
	url = git@github.com:your-org/saas-yourproduct-frontend.git

[submodule "yourproduct-backend"]
	path = yourproduct-backend
	url = git@github.com:your-org/saas-yourproduct-backend.git
```

> ⚠️ **HTTPS vs SSH**: If your CI uses a GitHub App token, submodule URLs might need to be HTTPS. The CI workflow handles this via the `token` parameter in `actions/checkout`.

---

## Step 3: Create Directory Structure

```bash
# Infrastructure services
mkdir -p infrastructure/{postgres,keycloak,terraform,traefik}

# CI/CD workflows
mkdir -p .github/workflows

# VS Code DX
mkdir -p .vscode/scripts

# Documentation
mkdir -p docs
```

Your workspace should now look like:

```mermaid
graph TD
    ROOT["saas-yourproduct-workspace/"] --> GH[".github/workflows/<br/><i>CI/CD pipelines (doc 07)</i>"]
    ROOT --> VS[".vscode/scripts/<br/><i>dev_start.sh, dev_stop.sh (doc 06)</i>"]
    ROOT --> DOCS["docs/<br/><i>Project documentation</i>"]
    ROOT --> INFRA["infrastructure/"]
    ROOT --> FE["yourproduct-frontend/<br/><i>Git submodule</i>"]
    ROOT --> BE["yourproduct-backend/<br/><i>Git submodule</i>"]
    ROOT --> GITMOD[".gitmodules"]

    INFRA --> PG["postgres/<br/><i>DB Dockerfile + init</i>"]
    INFRA --> KC["keycloak/<br/><i>IAM Dockerfile + realm</i>"]
    INFRA --> TF["terraform/<br/><i>Provisioner</i>"]
    INFRA --> TR["traefik/<br/><i>Local HTTPS gateway</i>"]
```

---

## Step 4: Create Foundational Files

### `.gitignore`

```gitignore
# Environment
.env

# Docker
docker-compose.*.yml
pgadmin_data/
postgres_data/

# Node
dist/
node_modules/
yourproduct-backend/dist/
yourproduct-backend/node_modules/
yourproduct-frontend/dist/
yourproduct-frontend/node_modules/
yourproduct-frontend/.angular/

# Terraform (root module)
.terraform/
*.tfstate
*.tfstate.backup
variables.json

# Misc
debug_test_base.yml
final_stack_config.yml
```

> 📌 **Do NOT ignore `.terraform.lock.hcl`** — this file pins your provider versions and should be committed.

---

### `.env.example`

This is the template for local development. Developers copy it to `.env`:

```bash
# =============================================================================
# Local Development Environment Variables
# =============================================================================
# Copy to .env:  cp .env.example .env
# =============================================================================

# --- Registry (used by docker-compose to set image names) ---
HARBOR_URL=harbor.service.automining.com.br
HARBOR_PROJECT=prod-public
TAG=latest

# --- Networking ---
DOMAIN=yourproduct.localhost
COMPOSE_PROJECT_NAME=yourproduct

# --- Database ---
POSTGRES_USER=postgres
POSTGRES_PASSWORD=changeme
POSTGRES_DB=yourdb

# --- Identity Provider ---
KEYCLOAK_ADMIN=admin
KEYCLOAK_ADMIN_PASSWORD=admin
KEYCLOAK_REALM=yourrealm
KEYCLOAK_CLIENT_ID_BACKEND=backend-service
KEYCLOAK_CLIENT_ID_FRONTEND=frontend-service
KEYCLOAK_CLIENT_SECRET=change-me

# --- Application ---
JWT_SECRET=local-dev-jwt-secret

# --- Email (optional) ---
MAIL_FROM=noreply@yourproduct.com
MAIL_USER=
MAIL_PASS=
```

---

### `package.json`

The workspace root needs a minimal `package.json` for semantic-release:

```json
{
  "name": "saas-yourproduct-workspace",
  "version": "1.0.0",
  "private": true,
  "description": "SaaS workspace for YourProduct",
  "scripts": {},
  "devDependencies": {}
}
```

> ℹ️ The `version` field is managed automatically by semantic-release. Don't update it manually.

---

### `.releaserc.json`

Semantic-release configuration:

```json
{
  "branches": ["main"],
  "plugins": [
    "@semantic-release/commit-analyzer",
    "@semantic-release/release-notes-generator",
    ["@semantic-release/npm", { "npmPublish": false }],
    ["@semantic-release/git", {
      "assets": ["package.json"],
      "message": "chore(release): ${nextRelease.version} [skip ci]\n\n${nextRelease.notes}"
    }],
    "@semantic-release/github"
  ]
}
```

**How this works:**
1. `commit-analyzer` reads conventional commits (`feat:`, `fix:`, `BREAKING CHANGE:`)
2. Determines next version (patch, minor, major)
3. `npm` updates `package.json` version (no publish)
4. `git` commits the version bump and tags it
5. `github` creates a GitHub Release

---

### `TRIGGER_CI.txt`

A convenience file — edit and commit it to trigger CI without code changes:

```
Bump this file to trigger a CI run.
Last trigger: initial
```

---

## Step 5: Initial Commit

```bash
git add -A
git commit -m "feat: initialize workspace structure

- Add frontend and backend submodules
- Create infrastructure directory skeleton
- Add .env.example, .gitignore, .releaserc.json
- Configure semantic-release"

git push origin main
```

---

## Step 6: Verify Submodule Checkout

When another developer clones your repo, they need to initialize submodules:

```bash
git clone --recurse-submodules git@github.com:your-org/saas-yourproduct-workspace.git

# Or if already cloned:
git submodule update --init --recursive
```

Your CI workflows handle this automatically via the `submodules: recursive` option in `actions/checkout`.

---

## 📋 Checklist

At this point you should have:

- [ ] GitHub repo created with submodules
- [ ] Directory structure: `infrastructure/`, `.github/workflows/`, `.vscode/scripts/`
- [ ] `.gitignore` covering env files, Terraform state, node artifacts
- [ ] `.env.example` with all local dev defaults
- [ ] `package.json` + `.releaserc.json` for semantic versioning
- [ ] Initial commit pushed to `main`

---

**Next:** [04 — Terraform Module](04-terraform-module.md)
