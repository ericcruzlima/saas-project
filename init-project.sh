#!/bin/bash
# =============================================================================
# Template SaaS — Project Initializer
#
# Creates a fully independent SaaS project from the template-saas template.
# This script:
#   1. Creates new private repos for frontend, backend, orchestrator
#      (from the template-app-* template repos)
#   2. Rewrites .gitmodules to point to the newly created repos
#   3. Re-initializes submodules from the new repos
#   4. Updates project references (CI, docker-compose, package.json, etc.)
#   5. Commits and pushes the wired-up result
#
# Prerequisites:
#   - GitHub CLI (gh) installed and authenticated
#   - Permissions to create repos under automining-br
#   - This repo was created via "Use this template" from template-saas
#
# Usage:
#   ./init-project.sh --prefix <project-prefix>
#
# Example:
#   ./init-project.sh --prefix client-x
#
#   Creates:
#     automining-br/client-x-frontend
#     automining-br/client-x-backend
#     automining-br/client-x-orchestrator
#
#   And rewires this monorepo to use them as submodules.
# =============================================================================
set -euo pipefail

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
ORG="automining-br"
PREFIX=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --prefix) PREFIX="$2"; shift 2 ;;
    -h|--help)
      echo "Usage: $0 --prefix <project-prefix>"
      echo ""
      echo "Example: $0 --prefix client-x"
      exit 0
      ;;
    *) echo "Unknown argument: $1"; exit 1 ;;
  esac
done

if [[ -z "$PREFIX" ]]; then
  echo "❌ Error: --prefix is required."
  echo "   Usage: $0 --prefix <project-prefix>"
  exit 1
fi

# ---------------------------------------------------------------------------
# Derived names
# ---------------------------------------------------------------------------
FRONTEND_REPO="${ORG}/${PREFIX}-frontend"
BACKEND_REPO="${ORG}/${PREFIX}-backend"
ORCHESTRATOR_REPO="${ORG}/${PREFIX}-orchestrator"
MONOREPO_NAME="${PREFIX}-saas"

TEMPLATE_FRONTEND="automining-br/template-app-frontend"
TEMPLATE_BACKEND="automining-br/template-app-backend"
TEMPLATE_ORCHESTRATOR="automining-br/template-app-orchestrator"

echo "============================================================"
echo "  Template SaaS — Project Initializer"
echo "============================================================"
echo ""
echo "  Prefix:         ${PREFIX}"
echo "  Monorepo:       ${MONOREPO_NAME} (under ${ORG})"
echo ""
echo "  Will create:"
echo "    → ${FRONTEND_REPO}"
echo "    → ${BACKEND_REPO}"
echo "    → ${ORCHESTRATOR_REPO}"
echo ""
echo "  From templates:"
echo "    ← ${TEMPLATE_FRONTEND}"
echo "    ← ${TEMPLATE_BACKEND}"
echo "    ← ${TEMPLATE_ORCHESTRATOR}"
echo ""

# ---------------------------------------------------------------------------
# Pre-flight checks
# ---------------------------------------------------------------------------
echo "🔍 Pre-flight checks..."

if ! command -v gh &>/dev/null; then
  echo "❌ GitHub CLI (gh) is not installed. Install it first: https://cli.github.com/"
  exit 1
fi

if ! gh auth status &>/dev/null; then
  echo "❌ GitHub CLI is not authenticated. Run: gh auth login"
  exit 1
fi

# Check we're in the root of the repo
if [[ ! -f ".gitmodules" ]]; then
  echo "❌ Must be run from the root of the template-saas repo."
  exit 1
fi

# Check that the repos don't already exist
for REPO in "$FRONTEND_REPO" "$BACKEND_REPO" "$ORCHESTRATOR_REPO"; do
  if gh repo view "$REPO" &>/dev/null; then
    echo "❌ Repository ${REPO} already exists. Aborting to avoid conflicts."
    exit 1
  fi
done

echo "✅ All checks passed."
echo ""

# ---------------------------------------------------------------------------
# Step 1: Create repos from templates
# ---------------------------------------------------------------------------
echo "📦 Creating repositories from templates..."

gh repo create "$FRONTEND_REPO" --template "$TEMPLATE_FRONTEND" --private --clone=false
echo "  ✅ ${FRONTEND_REPO}"

gh repo create "$BACKEND_REPO" --template "$TEMPLATE_BACKEND" --private --clone=false
echo "  ✅ ${BACKEND_REPO}"

gh repo create "$ORCHESTRATOR_REPO" --template "$TEMPLATE_ORCHESTRATOR" --private --clone=false
echo "  ✅ ${ORCHESTRATOR_REPO}"

echo ""

# ---------------------------------------------------------------------------
# Step 2: Rewrite .gitmodules
# ---------------------------------------------------------------------------
echo "🔧 Rewriting .gitmodules..."

cat > .gitmodules <<EOF
[submodule "frontend"]
        path = frontend
        url = https://github.com/${FRONTEND_REPO}
[submodule "backend"]
        path = backend
        url = https://github.com/${BACKEND_REPO}
[submodule "infrastructure/orchestrator"]
        path = infrastructure/orchestrator
        url = https://github.com/${ORCHESTRATOR_REPO}
EOF

echo "  ✅ .gitmodules updated"
echo ""

# ---------------------------------------------------------------------------
# Step 3: Deinit old submodules and re-initialize from new repos
# ---------------------------------------------------------------------------
echo "🔄 Re-initializing submodules..."

# Remove old submodule checkouts
git submodule deinit --all -f 2>/dev/null || true
rm -rf .git/modules/*

# Remove submodule working directories
rm -rf frontend backend infrastructure/orchestrator

# Sync config and re-init
git submodule sync
git submodule update --init --recursive

# Ensure each submodule is on the latest main branch HEAD
git submodule foreach 'git checkout main 2>/dev/null || git checkout -b main; git pull origin main --ff-only'

echo "  ✅ Submodules initialized from new repos (latest main)"
echo ""

# ---------------------------------------------------------------------------
# Step 4: Update CI workflow references
# ---------------------------------------------------------------------------
echo "📝 Updating CI workflow references..."

# Update sync-submodules.yml — repo list in app token
SAAS_REPO_NAME=$(basename "$(gh repo view --json name -q '.name' 2>/dev/null || echo "$MONOREPO_NAME")")
REPO_LIST="${SAAS_REPO_NAME},${PREFIX}-frontend,${PREFIX}-backend,${PREFIX}-orchestrator"

if [[ -f ".github/workflows/sync-submodules.yml" ]]; then
  sed -i "s|repositories: .*|repositories: ${REPO_LIST}|g" .github/workflows/sync-submodules.yml
  echo "  ✅ sync-submodules.yml"
fi

if [[ -f ".github/workflows/deploy-infra.yml" ]]; then
  sed -i "s|repositories: .*|repositories: ${REPO_LIST}|g" .github/workflows/deploy-infra.yml
  echo "  ✅ deploy-infra.yml"
fi

# Update Docker image names in deploy-infra.yml
if [[ -f ".github/workflows/deploy-infra.yml" ]]; then
  sed -i "s|template-app-frontend|${PREFIX}-frontend|g" .github/workflows/deploy-infra.yml
  sed -i "s|template-app-backend|${PREFIX}-backend|g" .github/workflows/deploy-infra.yml
  sed -i "s|template-app-orchestrator|${PREFIX}-orchestrator|g" .github/workflows/deploy-infra.yml
  sed -i "s|template-app-db|${PREFIX}-db|g" .github/workflows/deploy-infra.yml
  sed -i "s|template-app-iam|${PREFIX}-iam|g" .github/workflows/deploy-infra.yml
  sed -i "s|template-app-provisioner|${PREFIX}-provisioner|g" .github/workflows/deploy-infra.yml
  echo "  ✅ deploy-infra.yml (image names)"
fi

# Update publish-stack-terraform.yml artifact name
if [[ -f ".github/workflows/publish-stack-terraform.yml" ]]; then
  sed -i "s|template-saas-stack|${PREFIX}-saas-stack|g" .github/workflows/publish-stack-terraform.yml
  echo "  ✅ publish-stack-terraform.yml"
fi

echo ""

# ---------------------------------------------------------------------------
# Step 5: Update package.json
# ---------------------------------------------------------------------------
echo "📝 Updating package.json..."

if [[ -f "package.json" ]]; then
  sed -i "s|template-saas-workspace|${MONOREPO_NAME}-workspace|g" package.json
  echo "  ✅ package.json"
fi

echo ""

# ---------------------------------------------------------------------------
# Step 6: Update VS Code settings (task labels + tooltips)
# ---------------------------------------------------------------------------
echo "📝 Updating VS Code configuration..."

if [[ -f ".vscode/settings.json" ]]; then
  sed -i "s|TEMPLATE-APP|${PREFIX^^}|g" .vscode/settings.json
  echo "  ✅ .vscode/settings.json"
fi

if [[ -f ".vscode/tasks.json" ]]; then
  sed -i "s|TEMPLATE-APP|${PREFIX^^}|g" .vscode/tasks.json
  echo "  ✅ .vscode/tasks.json"
fi

echo ""

# ---------------------------------------------------------------------------
# Step 7: Update application-layer references
# ---------------------------------------------------------------------------
echo "📝 Updating application-layer references..."

# Derived safe names
DB_PREFIX=$(echo "$PREFIX" | tr '-' '_')
UPPER_PREFIX=$(echo "$PREFIX" | tr '[:lower:]' '[:upper:]' | tr '-' '_')
DISPLAY_NAME=$(echo "$PREFIX" | sed 's/-/ /g' | sed 's/\b\(.\)/\u\1/g')

# --- Files outside the Helm chart ---
APP_FILES=(
  docker-compose.yml
  main.tf
  variables.tf
  versions.tf
  infrastructure/terraform/main.tf
  infrastructure/terraform/variables.tf
  infrastructure/terraform/outputs.tf
  infrastructure/terraform/versions.tf
  infrastructure/terraform/entrypoint.sh
  infrastructure/postgres/init.sql.template
  infrastructure/postgres/entrypoint.sh
  infrastructure/keycloak/Dockerfile
  infrastructure/postgres/Dockerfile
  infrastructure/terraform/Dockerfile
  infrastructure/traefik/Dockerfile
  .env.example
  .vscode/scripts/dev_start.sh
  .vscode/scripts/dev_stop.sh
  package.json
)

for f in "${APP_FILES[@]}"; do
  if [[ -f "$f" ]]; then
    # Order: most-specific first to avoid partial-match collisions
    sed -i "s|APP_DB_PASSWORD|${UPPER_PREFIX}_DB_PASSWORD|g" "$f"
    sed -i "s|TEMPLATE_APP|${UPPER_PREFIX}|g"               "$f"
    sed -i "s|Template App|${DISPLAY_NAME}|g"               "$f"
    sed -i "s|template_app|${DB_PREFIX}|g"                   "$f"
    sed -i "s|template-app|${PREFIX}|g"                      "$f"
  fi
done
echo "  ✅ Infra, Terraform, Docker Compose, Postgres, VS Code scripts"

# Also update package.json and package-lock.json (TEMPLATE_APP already replaced above)
if [[ -f "package.json" ]]; then
  sed -i "s|template-saas|${MONOREPO_NAME}|g" package.json
fi
if [[ -f "package-lock.json" ]]; then
  sed -i "s|template-saas|${MONOREPO_NAME}|g" package-lock.json
fi

# --- Update README.md: strip template-only sections, update title ---
if [[ -f "README.md" ]]; then
  # Replace title and banner
  sed -i "1s|.*|# ${MONOREPO_NAME}|" README.md
  sed -i 's|> 🧬 .*|> Generated from [template-saas](https://github.com/automining-br/template-saas).|' README.md
  sed -i "s|deployment template for|deployment stack for|" README.md

  # Remove "Creating a New Project from This Template" and "Template Maintenance" sections
  awk '
    /^## 🚀 Creating/ { skip=1; next }
    /^## / && skip     { skip=0 }
    /^## Template Maintenance/ { skip=1; next }
    !skip { print }
  ' README.md > README.md.tmp && mv README.md.tmp README.md

  echo "  ✅ README.md (title, template sections removed)"
fi

# --- Rename Helm chart directory ---
if [[ -d "charts/template-app" ]]; then
  mv charts/template-app "charts/${PREFIX}"
  echo "  ✅ Renamed charts/template-app → charts/${PREFIX}"
fi

# --- Helm chart files (all templates, values, Chart.yaml, helpers) ---
find "charts/${PREFIX}" -type f \( -name '*.yaml' -o -name '*.yml' -o -name '*.tpl' \) | while read -r f; do
  sed -i "s|TEMPLATE_APP|${UPPER_PREFIX}|g"  "$f"
  sed -i "s|Template App|${DISPLAY_NAME}|g"  "$f"
  sed -i "s|template_app|${DB_PREFIX}|g"     "$f"
  sed -i "s|template-app|${PREFIX}|g"        "$f"
done
echo "  ✅ Helm chart templates updated"

# Rename realm JSON key in Helm templates
if [[ -f "charts/${PREFIX}/templates/keycloak/configmap-realm.yaml" ]]; then
  sed -i "s|app-realm.json|${PREFIX}-realm.json|g" \
    "charts/${PREFIX}/templates/keycloak/configmap-realm.yaml"
fi
if [[ -f "charts/${PREFIX}/templates/keycloak/job-init.yaml" ]]; then
  sed -i "s|app-realm.json|${PREFIX}-realm.json|g" \
    "charts/${PREFIX}/templates/keycloak/job-init.yaml"
fi
echo "  ✅ Realm JSON filename updated"

echo ""

# ---------------------------------------------------------------------------
# Step 8: Update submodule-internal references
# ---------------------------------------------------------------------------
echo "📝 Updating references inside submodules..."

SUBMODULE_DIRS=("frontend" "backend" "infrastructure/orchestrator")

for SM_DIR in "${SUBMODULE_DIRS[@]}"; do
  if [[ ! -d "$SM_DIR/.git" ]] && [[ ! -f "$SM_DIR/.git" ]]; then
    echo "  ⚠️  Skipping ${SM_DIR} (not a submodule)"
    continue
  fi

  echo "  🔧 ${SM_DIR}..."

  # Replace in all relevant file types (skip Flyway migrations, .git, node_modules)
  find "$SM_DIR" -type f \
    \( -name '*.java' -o -name '*.yml' -o -name '*.yaml' -o -name '*.xml' \
       -o -name '*.json' -o -name '*.sh' -o -name '*.sql' -o -name '*.html' \
       -o -name '*.md' -o -name '*.ts' -o -name '*.scss' -o -name '*.css' \
       -o -name 'Dockerfile' -o -name 'Dockerfile.*' -o -name '.env*' \
       -o -name '*.model' -o -name '*.py' -o -name '*.bpmn' -o -name '*.txt' \) \
    -not -path '*/.git/*' \
    -not -path '*/node_modules/*' \
    -not -path '*/db/migration/V0*' \
    -exec sed -i \
      -e "s|APP_DB_PASSWORD|${UPPER_PREFIX}_DB_PASSWORD|g" \
      -e "s|TEMPLATE_APP|${UPPER_PREFIX}|g" \
      -e "s|Template App|${DISPLAY_NAME}|g" \
      -e "s|template_app|${DB_PREFIX}|g" \
      -e "s|template-app|${PREFIX}|g" \
      {} +

  # Commit and push the submodule
  (
    cd "$SM_DIR"
    git add -A
    if ! git diff --cached --quiet; then
      git commit -m "feat: initialize as ${PREFIX} project (from template)"
      git push
      echo "    ✅ ${SM_DIR} updated and pushed"
    else
      echo "    ℹ️  ${SM_DIR} — no changes needed"
    fi
  )
done

echo ""

# ---------------------------------------------------------------------------
# Step 9: Update git hooks
# ---------------------------------------------------------------------------
echo "📝 Updating git hooks..."

for hook in .githooks/*; do
  if [[ -f "$hook" ]]; then
    echo "  ✅ $(basename "$hook") (already generic)"
  fi
done

echo ""

# ---------------------------------------------------------------------------
# Step 10: Create initialization sentinel + Self-destruct + Commit
# ---------------------------------------------------------------------------
echo "🧹 Finalizing..."

# Create the .initialized sentinel — CI workflows require this file to proceed.
# Without it, semantic-release, Docker image builds, and OCI publishes are skipped.
cat > .initialized <<SENTINEL
# This file signals that init-project.sh has been run and this is a real project.
# CI workflows (ci.yml, deploy-infra.yml, publish-stack-terraform.yml) check for
# its existence before building/publishing. Do NOT delete this file.
project=${MONOREPO_NAME}
created=$(date -u +%Y-%m-%dT%H:%M:%SZ)
SENTINEL
echo "  ✅ Created .initialized sentinel (CI guard)"

# Remove this init script — it's only needed once
rm -f init-project.sh

echo "  ✅ Removed init-project.sh (one-time use)"
echo ""

# ---------------------------------------------------------------------------
# Step 11: Commit and push
# ---------------------------------------------------------------------------
echo "📤 Committing and pushing..."

git add -A
git commit -m "feat: initialize ${MONOREPO_NAME} from template-saas

- Created ${FRONTEND_REPO} from template-app-frontend
- Created ${BACKEND_REPO} from template-app-backend
- Created ${ORCHESTRATOR_REPO} from template-app-orchestrator
- Rewired .gitmodules to new repos
- Updated all template-app → ${PREFIX} references (monorepo + submodules)
- Updated CI workflows, package.json, VS Code config, Helm charts
- Updated Terraform, Docker Compose, Postgres, Keycloak provisioner
- Updated submodule configs (pom.xml, application.yml, realm, roles, etc.)
- Created .initialized sentinel (CI guard)
- Removed init-project.sh (one-time bootstrap)"

git push

echo ""
echo "============================================================"
echo "  ✅ Project ${MONOREPO_NAME} initialized successfully!"
echo "============================================================"
echo ""
echo "  Monorepo:       $(git remote get-url origin)"
echo "  Frontend:       https://github.com/${FRONTEND_REPO}"
echo "  Backend:        https://github.com/${BACKEND_REPO}"
echo "  Orchestrator:   https://github.com/${ORCHESTRATOR_REPO}"
echo ""
echo "  Next steps:"
echo "    1. Configure GitHub App secrets (SAAS_APP_ID, SAAS_APP_PRIVATE_KEY)"
echo "    2. Configure Harbor secrets (SAAS_HARBOR_REGISTRY, SAAS_HARBOR_USERNAME, SAAS_HARBOR_PASSWORD)"
echo "    3. cp .env.example .env && edit values"
echo "    4. bash .vscode/scripts/dev_start.sh"
echo ""
echo "  Happy coding! 🚀"
