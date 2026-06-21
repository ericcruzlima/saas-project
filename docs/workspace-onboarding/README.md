# 🏗️ Universal SaaS Workspace — Onboarding Guide

> **How to take any basic monorepo into a fully compatible, production-grade SaaS app-stack workspace.**

This guide captures the complete methodology used in the **Exploration Workspace** and generalizes it for any product team joining the SaaS platform.

---

## 📚 Documentation Map

| # | Document | What You'll Learn |
|---|----------|------------------|
| **01** | [Overview & Architecture](01-overview.md) | The mental model, key principles, and end-to-end flow |
| **02** | [Prerequisites](02-prerequisites.md) | Tools, credentials, skills, and infrastructure you need |
| **03** | [Repository Setup](03-repository-setup.md) | Creating the monorepo, adding submodules, directory structure |
| **04** | [Terraform Module](04-terraform-module.md) | Writing `main.tf`, `variables.tf`, `versions.tf` — the production artifact |
| **05** | [Docker Images](05-docker-images.md) | Building compliant Dockerfiles for every component |
| **06** | [Local DX Setup](06-local-dx-setup.md) | `docker-compose.yml`, local Traefik, dev scripts, VS Code tasks |
| **07** | [CI/CD Pipelines](07-cicd-pipelines.md) | GitHub Actions: versioning, image builds, Terraform artifact publication |
| **08** | [Validation & Testing](08-validation.md) | Verifying your stack end-to-end: local, CI, and production readiness |
| **09** | [Troubleshooting](09-troubleshooting.md) | Common issues and field-tested solutions |
| **10** | [Best Practices](10-best-practices.md) | Patterns, conventions, and lessons learned |

---

## 🚀 Quick Navigation

**"I'm setting up a brand-new workspace from scratch"**
→ Start at [01-overview.md](01-overview.md) and proceed sequentially.

**"I already have a monorepo, I just need CI/CD + Terraform"**
→ Jump to [04-terraform-module.md](04-terraform-module.md) → [07-cicd-pipelines.md](07-cicd-pipelines.md).

**"I have everything but need local DX"**
→ Go to [06-local-dx-setup.md](06-local-dx-setup.md).

**"Something is broken"**
→ Check [09-troubleshooting.md](09-troubleshooting.md).

---

## 🎯 What You'll Build

By the end of this guide, your workspace will have:

```mermaid
graph TD
    ROOT["your-workspace/"] --> TF_FILES
    ROOT --> COMPOSE["docker-compose.yml<br/><i>Local DX only</i>"]
    ROOT --> DOTFILES[".env.example &bull; .releaserc.json<br/>package.json &bull; README.md"]
    ROOT --> FE["your-frontend/<br/><i>Git submodule</i>"]
    ROOT --> BE["your-backend/<br/><i>Git submodule</i>"]
    ROOT --> INFRA["infrastructure/"]
    ROOT --> GH[".github/workflows/"]
    ROOT --> VSCODE[".vscode/"]

    subgraph TF_FILES ["Terraform Module (production artifact)"]
        MAIN["main.tf"]
        VARS["variables.tf"]
        VERS["versions.tf"]
        LOCK[".terraform.lock.hcl"]
    end

    INFRA --> PG["postgres/"]
    INFRA --> KC["keycloak/"]
    INFRA --> TFP["terraform/<br/><i>provisioner</i>"]
    INFRA --> TR["traefik/<br/><i>local HTTPS</i>"]

    GH --> CI_YML["ci.yml"]
    GH --> DEPLOY_YML["deploy-infra.yml"]
    GH --> PUB_YML["publish-stack-terraform.yml"]

    VSCODE --> TASKS["tasks.json"]
    VSCODE --> SCRIPTS["scripts/<br/>dev_start.sh &bull; dev_stop.sh"]
```

**Deliverables to Harbor:**
- ✅ N Docker images (one per component)
- ✅ 1 OCI artifact with 2 layers: `module.tar.gz` + `variables.json`

**Developer Experience:**
- ✅ `git clone` → open in VS Code → run task → start coding
- ✅ Local HTTPS with Traefik (mirrors production exactly)
- ✅ No manual database/auth setup
- ✅ Conventional commits → automatic versioning → automatic publishing

---

## 📖 Reference Implementation

This guide uses the **Exploration Workspace** (`saas-exploration-workspace`) as the reference. When in doubt, consult its source code:

| Component | Reference |
|-----------|-----------|
| Terraform Module | `main.tf`, `variables.tf`, `versions.tf` at workspace root |
| CI/CD Workflows | `.github/workflows/` |
| Docker Images | `infrastructure/` + submodule Dockerfiles |
| Local DX | `docker-compose.yml` + `.vscode/scripts/` |

---

## 🤝 Contributing

As your team implements your workspace, **contribute back**:
- Found a gotcha? Add it to [09-troubleshooting.md](09-troubleshooting.md).
- Discovered a better pattern? Update [10-best-practices.md](10-best-practices.md).
- Different tech stack? Create a section in the relevant doc with your variant.

---

**Ready?** → [01-overview.md](01-overview.md)
