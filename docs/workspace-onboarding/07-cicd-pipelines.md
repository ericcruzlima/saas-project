# 07 — CI/CD Pipelines

> Three GitHub Actions workflows that automate versioning, image building, and Terraform module publishing.

---

## Pipeline Overview

```mermaid
flowchart TD
    PUSH["Push to main<br/>(conventional commit)"] --> CI

    subgraph CI ["1. ci.yml — Semantic Release"]
        direction LR
        C1["Analyze commits"] --> C2["Bump version"] --> C3["Generate CHANGELOG"] --> C4["Create GitHub Release + tag"]
    end

    CI --> DEPLOY
    CI --> PUB

    subgraph DEPLOY ["2. deploy-infra.yml — on release published"]
        direction LR
        D1["Build all Docker images"] --> D2["Push to Harbor with release tag"]
    end

    subgraph PUB ["3. publish-stack-terraform.yml — on release published"]
        direction LR
        P1["Validate Terraform module"] --> P2["Generate variables.json"] --> P3["Package module.tar.gz"] --> P4["ORAS push 2-layer OCI artifact"]
    end
```

Pipelines 2 and 3 are triggered by pipeline 1's release, so they run in parallel after a version bump.

---

## Pipeline 1: Semantic Versioning (`ci.yml`)

**Trigger:** Push to `main`  
**Purpose:** Automated semver based on conventional commits

```yaml
name: CI

on:
  push:
    branches: [main]

permissions:
  contents: write
  issues: write
  pull-requests: write

jobs:
  release:
    runs-on: ubuntu-latest
    steps:
      - name: Checkout
        uses: actions/checkout@v4
        with:
          fetch-depth: 0                   # Full history for semantic-release
          submodules: true                  # ← Critical: checkout submodules
          token: ${{ secrets.GH_TOKEN }}

      - name: Setup Node.js
        uses: actions/setup-node@v4
        with:
          node-version: "lts/*"

      - name: Install dependencies
        run: npm ci

      - name: Semantic Release
        env:
          GITHUB_TOKEN: ${{ secrets.GH_TOKEN }}
        run: npx semantic-release
```

### Semantic Release Configuration

**Path:** `.releaserc.json`

```json
{
  "branches": ["main"],
  "plugins": [
    "@semantic-release/commit-analyzer",
    "@semantic-release/release-notes-generator",
    ["@semantic-release/npm", { "npmPublish": false }],
    "@semantic-release/git",
    "@semantic-release/github"
  ]
}
```

### Commit Convention → Version Bump

| Commit Prefix | Bump | Example |
|---------------|------|---------|
| `fix:` | PATCH | `fix: correct nginx proxy path` |
| `feat:` | MINOR | `feat: add email notification` |
| `feat:` + `BREAKING CHANGE` footer | MAJOR | `feat: migrate to Terraform` + `BREAKING CHANGE: sre.json removed` |
| `chore:`, `docs:`, `ci:` | No release | `docs: update README` |

---

## Pipeline 2: Docker Image Publishing (`deploy-infra.yml`)

**Trigger:** GitHub Release published (by semantic-release)  
**Purpose:** Build and push all Docker images to Harbor

```yaml
name: Deploy Infrastructure

on:
  release:
    types: [published]

env:
  HARBOR_URL: harbor.service.automining.com.br
  HARBOR_PROJECT: prod-public

jobs:
  build-and-push:
    runs-on: ubuntu-latest
    steps:
      - name: Checkout
        uses: actions/checkout@v4
        with:
          submodules: true         # ← Must checkout submodules for build context

      - name: Extract version
        id: version
        run: echo "tag=${GITHUB_REF_NAME#v}" >> $GITHUB_OUTPUT

      - name: Login to Harbor
        uses: docker/login-action@v3
        with:
          registry: ${{ env.HARBOR_URL }}
          username: ${{ secrets.HARBOR_USER }}
          password: ${{ secrets.HARBOR_PASSWORD }}

      # --- Database ---
      - name: Build and Push Database
        uses: docker/build-push-action@v4
        with:
          context: ./infrastructure/postgres
          push: true
          tags: |
            ${{ env.HARBOR_URL }}/${{ env.HARBOR_PROJECT }}/yourproduct-db:${{ steps.version.outputs.tag }}
            ${{ env.HARBOR_URL }}/${{ env.HARBOR_PROJECT }}/yourproduct-db:latest

      # --- Keycloak ---
      - name: Build and Push IAM
        uses: docker/build-push-action@v4
        with:
          context: .                                         # ← Workspace root!
          file: ./infrastructure/keycloak/Dockerfile
          push: true
          tags: |
            ${{ env.HARBOR_URL }}/${{ env.HARBOR_PROJECT }}/yourproduct-iam:${{ steps.version.outputs.tag }}
            ${{ env.HARBOR_URL }}/${{ env.HARBOR_PROJECT }}/yourproduct-iam:latest

      # --- Backend ---
      - name: Build and Push Backend
        uses: docker/build-push-action@v4
        with:
          context: ./yourproduct-backend
          push: true
          tags: |
            ${{ env.HARBOR_URL }}/${{ env.HARBOR_PROJECT }}/saas-yourproduct-backend:${{ steps.version.outputs.tag }}
            ${{ env.HARBOR_URL }}/${{ env.HARBOR_PROJECT }}/saas-yourproduct-backend:latest

      # --- Frontend ---
      - name: Build and Push Frontend
        uses: docker/build-push-action@v4
        with:
          context: ./yourproduct-frontend
          push: true
          tags: |
            ${{ env.HARBOR_URL }}/${{ env.HARBOR_PROJECT }}/saas-yourproduct-frontend:${{ steps.version.outputs.tag }}
            ${{ env.HARBOR_URL }}/${{ env.HARBOR_PROJECT }}/saas-yourproduct-frontend:latest

      # --- Provisioner ---
      - name: Build and Push Provisioner
        uses: docker/build-push-action@v4
        with:
          context: ./infrastructure/terraform
          push: true
          tags: |
            ${{ env.HARBOR_URL }}/${{ env.HARBOR_PROJECT }}/yourproduct-provisioner:${{ steps.version.outputs.tag }}
            ${{ env.HARBOR_URL }}/${{ env.HARBOR_PROJECT }}/yourproduct-provisioner:latest
```

### Key Patterns

1. **Submodule checkout** — `submodules: true` is mandatory; backend and frontend repos are submodules
2. **Build context for Keycloak** — Must be `.` (workspace root) if Dockerfile copies from submodule paths
3. **Dual tags** — Every image gets both a version tag (`1.2.3`) and `latest`
4. **Version extraction** — Strips the `v` prefix from the GitHub tag (`v1.2.3` → `1.2.3`)

---

## Pipeline 3: Terraform Module Publishing (`publish-stack-terraform.yml`)

**Trigger:** GitHub Release published  
**Purpose:** Validate, package, and publish the Terraform module as an OCI artifact

```yaml
name: Publish Stack (Terraform)

on:
  release:
    types: [published]

env:
  HARBOR_URL: harbor.service.automining.com.br
  HARBOR_PROJECT: prod-public
  STACK_ARTIFACT: saas-yourproduct-stack

jobs:
  publish:
    runs-on: ubuntu-latest
    steps:
      - name: Checkout
        uses: actions/checkout@v4

      - name: Extract version
        id: version
        run: echo "tag=${GITHUB_REF_NAME#v}" >> $GITHUB_OUTPUT

      # --- Login ---
      - name: Login to Harbor
        run: |
          echo "${{ secrets.HARBOR_PASSWORD }}" | \
            oras login ${{ env.HARBOR_URL }} \
              -u ${{ secrets.HARBOR_USER }} \
              --password-stdin

      # --- Install tools ---
      - name: Install ORAS
        uses: oras-project/setup-oras@v1
        with:
          version: "1.1.0"

      - name: Install terraform-config-inspect
        run: |
          go install github.com/hashicorp/terraform-config-inspect@latest
          echo "$(go env GOPATH)/bin" >> $GITHUB_PATH

      # --- Validate compliance ---
      - name: Validate Terraform module
        run: |
          set -e
          echo "Checking main.tf exists..."
          test -f main.tf || { echo "ERROR: main.tf not found"; exit 1; }

          echo "Checking all variables have descriptions..."
          MISSING=$(grep -c 'description' variables.tf || true)
          TOTAL=$(grep -c 'variable "' variables.tf || true)
          if [ "$MISSING" -lt "$TOTAL" ]; then
            echo "WARNING: Some variables may lack descriptions"
          fi

          echo "Running terraform validate..."
          terraform init -backend=false
          terraform validate

      # --- Generate metadata ---
      - name: Generate variables.json
        run: |
          terraform-config-inspect --json . | \
            jq '.variables' > variables.json
          echo "Generated variables.json:"
          cat variables.json

      # --- Package ---
      - name: Package Terraform module
        run: |
          tar -czf module.tar.gz \
            main.tf \
            variables.tf \
            versions.tf

      # --- Publish ---
      - name: Push OCI artifact
        run: |
          REPO="${HARBOR_URL}/${HARBOR_PROJECT}/${STACK_ARTIFACT}"

          oras push "${REPO}:${{ steps.version.outputs.tag }}" \
            module.tar.gz:application/vnd.terraform.module.v1+tar+gzip \
            variables.json:application/vnd.terraform.config.v1+json

          oras push "${REPO}:latest" \
            module.tar.gz:application/vnd.terraform.module.v1+tar+gzip \
            variables.json:application/vnd.terraform.config.v1+json

          echo "Published:"
          echo "  ${REPO}:${{ steps.version.outputs.tag }}"
          echo "  ${REPO}:latest"
```

### OCI Artifact Anatomy

The published artifact has exactly **2 layers**:

| Layer | File | MIME Type | Purpose |
|-------|------|-----------|---------|
| 1 | `module.tar.gz` | `application/vnd.terraform.module.v1+tar+gzip` | The Terraform module (main.tf, variables.tf, versions.tf) |
| 2 | `variables.json` | `application/vnd.terraform.config.v1+json` | Machine-readable variable metadata for the Orders UI |

The Deploy Engine pulls this artifact, extracts it, renders the `variables.json` as a form in the Orders App, and runs `terraform apply` with user-provided values.

---

## Secrets Configuration

All three pipelines require these GitHub repository secrets:

| Secret | Used By | Purpose |
|--------|---------|---------|
| `GH_TOKEN` | ci.yml | GitHub App token (create releases, push tags) |
| `HARBOR_USER` | deploy-infra.yml, publish-stack-terraform.yml | Harbor robot account |
| `HARBOR_PASSWORD` | deploy-infra.yml, publish-stack-terraform.yml | Harbor robot password |

Configure in: Repository → Settings → Secrets and variables → Actions

---

## Trigger File Pattern

Sometimes you need to re-trigger CI without a code change. Add a trigger file:

**Path:** `TRIGGER_CI.txt`

```
Increment the number below and push to trigger a new release:
trigger: 1
```

With a `chore:` commit, this won't create a release. To trigger a release, use:

```bash
echo "trigger: $(date +%s)" > TRIGGER_CI.txt
git add TRIGGER_CI.txt
git commit -m "fix: trigger rebuild"
git push
```

---

## 📋 Checklist

- [ ] `ci.yml` uses `fetch-depth: 0` and `submodules: true`
- [ ] `.releaserc.json` present with all required plugins
- [ ] `package.json` has semantic-release dev dependencies
- [ ] `deploy-infra.yml` builds all 5 images with correct build contexts
- [ ] Keycloak build context is workspace root (`.`)
- [ ] All images get both version and `latest` tags
- [ ] `publish-stack-terraform.yml` validates before publishing
- [ ] `variables.json` is generated (not hand-written)
- [ ] OCI artifact has 2 layers with correct MIME types
- [ ] All three secrets configured in GitHub repository settings
- [ ] Test: push a `feat:` commit → verify release → verify images → verify OCI artifact

---

**Next:** [08 — Validation](08-validation.md)
