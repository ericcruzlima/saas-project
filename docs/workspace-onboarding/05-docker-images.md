# 05 — Docker Images

> Building compliant Dockerfiles for every component in your stack: database, identity provider, backend, frontend, and provisioner.

---

## Image Registry Layout

Every workspace publishes to Harbor under a consistent naming scheme:

```mermaid
graph TD
    HARBOR["harbor.service.automining.com.br/prod-public/"] --> DB["yourproduct-db:latest<br/>Database"]
    HARBOR --> IAM["yourproduct-iam:latest<br/>Identity Provider"]
    HARBOR --> PROV["yourproduct-provisioner:latest<br/>Terraform provisioner"]
    HARBOR --> BE["saas-yourproduct-backend:latest<br/>Application backend"]
    HARBOR --> FE["saas-yourproduct-frontend:latest<br/>Application frontend"]
    HARBOR --> STACK["saas-yourproduct-stack:latest<br/>OCI artifact (Terraform module)"]
```

Infrastructure images use `{product}-{component}`. Application images use `saas-{product}-{component}`.

---

## Required Labels

Every image **must** include these OCI labels:

```dockerfile
LABEL com.automining.title="Human-Readable Name"
LABEL com.automining.description="What this image does"
LABEL com.automining.category="Category"
```

Valid categories: `Database`, `Identity Provider`, `Backend`, `Frontend`, `Provisioner`

These labels are indexed by Harbor and used by the SaaS platform for filtering and display.

---

## Image 1: Database

**Path:** `infrastructure/postgres/Dockerfile`

```dockerfile
FROM postgis/postgis:15-3.3

LABEL com.automining.title="YourProduct Database"
LABEL com.automining.description="PostgreSQL with required extensions"
LABEL com.automining.category="Database"

# Copy initialization scripts (run once on first start)
COPY init.sql /docker-entrypoint-initdb.d/
```

**Path:** `infrastructure/postgres/init.sql`

```sql
-- Extensions required by the application
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";
CREATE EXTENSION IF NOT EXISTS "postgis";

-- Schemas for multi-service isolation
CREATE SCHEMA IF NOT EXISTS keycloak;
-- App schemas are created by Prisma migrations (or your ORM)
```

**Key points:**
- Use the official PostGIS image (or plain `postgres:15` if you don't need GIS)
- `init.sql` runs only on first container start (when volume is empty)
- Never put application data/seeds in `init.sql` — that's the provisioner's job
- Healthcheck is defined in Terraform, not in the Dockerfile

---

## Image 2: Identity Provider (Keycloak)

**Path:** `infrastructure/keycloak/Dockerfile`

```dockerfile
FROM bitnamilegacy/keycloak:21.1.2

LABEL com.automining.title="YourProduct IAM"
LABEL com.automining.description="Keycloak with pre-configured realm and themes"
LABEL com.automining.category="Identity Provider"

# Copy custom themes (if any)
# ⚠️ Build context must be workspace root if themes are in a submodule
COPY yourproduct-backend/themes/*.jar /opt/bitnami/keycloak/providers/

CMD ["/opt/bitnami/scripts/keycloak/run.sh"]
```

> ⚠️ **Build context matters!** If the Keycloak image needs files from a submodule (like themes), the build context must be set to the workspace root in both `docker-compose.yml` and `deploy-infra.yml`:
> ```yaml
> # docker-compose.yml
> keycloak:
>   build:
>     context: .                                    # Workspace root
>     dockerfile: ./infrastructure/keycloak/Dockerfile
> ```
> ```yaml
> # deploy-infra.yml
> - name: Build and Push IAM
>   uses: docker/build-push-action@v4
>   with:
>     context: .                                    # Workspace root
>     file: ./infrastructure/keycloak/Dockerfile
> ```

### Environment Variables at Runtime

Keycloak is configured entirely via environment variables (no realm JSON import needed):

| Variable | Purpose | Typical Value |
|----------|---------|---------------|
| `KEYCLOAK_HTTP_PORT` | Internal listen port | `8081` |
| `KEYCLOAK_ADMIN` | Admin username | `admin` |
| `KEYCLOAK_ADMIN_PASSWORD` | Admin password | (secret) |
| `KEYCLOAK_DATABASE_HOST` | PostgreSQL hostname | `db` |
| `KEYCLOAK_DATABASE_USER` | DB user | = `POSTGRES_USER` |
| `KEYCLOAK_DATABASE_PASSWORD` | DB password | = `POSTGRES_PASSWORD` |
| `KEYCLOAK_DATABASE_NAME` | DB name | = `POSTGRES_DB` |
| `KEYCLOAK_DATABASE_SCHEMA` | DB schema | `keycloak` |
| `KC_HTTP_RELATIVE_PATH` | URL path prefix | `/auth` |
| `KC_HOSTNAME_URL` | Public URL | `https://${DOMAIN}/auth` |
| `KC_PROXY` | Proxy mode | `edge` (TLS terminated by Traefik) |

---

## Image 3: Application Backend

**Path:** Backend submodule's own `Dockerfile` (you typically don't modify this)

### Typical NestJS Backend Dockerfile

```dockerfile
# --- Build stage ---
FROM node:20.19.0 AS development
WORKDIR /usr/app
COPY package.json yarn.lock .yarnrc.yml .yarn/ ./
RUN corepack enable && yarn install

FROM development AS build
COPY . .
RUN yarn generate && yarn build    # Prisma generate + NestJS build

# --- Production stage ---
FROM node:20.19.0 AS production
LABEL com.automining.title="YourProduct Backend"
LABEL com.automining.description="Backend API service"
LABEL com.automining.category="Backend"

WORKDIR /usr/app
COPY --from=build /usr/app/node_modules ./node_modules
COPY --from=build /usr/app/dist ./dist
COPY --from=build /usr/app/prisma ./prisma
COPY --from=build /usr/app/package.json ./
COPY --from=build /usr/app/proxy.js ./       # If you have a proxy sidecar

EXPOSE 8000
CMD ["node", "dist/src/main"]
```

### Backend Startup Command (in Terraform)

The backend often needs to:
1. Wait for the database to be ready
2. Run database migrations
3. Start optional sidecars (e.g., Keycloak proxy)
4. Start the main application

This is handled via the `command` attribute in `main.tf`:

```hcl
command = [
  "/bin/sh", "-c",
  "until nc -z db 5432; do echo 'Waiting for db...'; sleep 2; done; npx prisma migrate deploy && node dist/src/main"
]
```

Or if you have a Keycloak proxy sidecar:

```hcl
command = [
  "/bin/sh", "-c",
  "until nc -z db 5432; do sleep 2; done; npx prisma migrate deploy && node proxy.js & node dist/src/main"
]
```

---

## Image 4: Application Frontend

**Path:** Frontend submodule's own `Dockerfile` (you typically don't modify this)

### Typical Angular/React Frontend Dockerfile

```dockerfile
# --- Build stage ---
FROM node:lts-jod AS build
WORKDIR /usr/app
COPY package.json yarn.lock .yarnrc.yml .yarn/ ./
RUN corepack enable && yarn install
COPY . .
RUN yarn build

# --- Production stage ---
FROM nginx:latest AS prod
LABEL com.automining.title="YourProduct Frontend"
LABEL com.automining.description="Frontend UI service"
LABEL com.automining.category="Frontend"

COPY --from=build /usr/app/dist/yourapp /usr/share/nginx/html
COPY ./nginx-custom.conf /etc/nginx/conf.d/default.conf
COPY ./nginx.conf /etc/nginx/nginx.conf
COPY ./entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

EXPOSE 80
ENTRYPOINT ["/entrypoint.sh"]
CMD ["nginx", "-g", "daemon off;"]
```

### The Entrypoint Script (Runtime Configuration)

The frontend generates `config.json` at container startup from environment variables:

**`entrypoint.sh`:**
```bash
#!/bin/sh
cat <<EOF > /usr/share/nginx/html/assets/config.json
{
  "keycloakUrl": "${KEYCLOAK_URL:-http://localhost:8081}",
  "keycloakRealm": "${KEYCLOAK_REALM:-myrealm}",
  "keycloakClientId": "${KEYCLOAK_CLIENT_ID:-frontend-service}",
  "apiUrl": "${API_URL:-http://localhost:8000/api}"
}
EOF
exec "$@"
```

This pattern is critical: the frontend is built once (static files), but configured at runtime via env vars.

### Nginx Reverse Proxy Configuration

**`nginx-custom.conf`:**
```nginx
server {
    listen 80;
    gzip on;
    gzip_level 9;

    # Reverse proxy API calls to the backend container
    location /api/ {
        proxy_pass http://backend:8000/api/;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
    }

    # SPA fallback
    location / {
        root /usr/share/nginx/html;
        index index.html;
        try_files $uri $uri/ /index.html =404;
    }
}
```

> ⚠️ **The upstream hostname `backend` must match the Docker DNS alias** set in `main.tf`:
> ```hcl
> networks_advanced {
>   name    = docker_network.internal.id
>   aliases = ["backend"]    # ← This is what nginx resolves
> }
> ```
> If this alias is wrong, nginx will return `502 Bad Gateway`.

---

## Image 5: Terraform Provisioner

**Path:** `infrastructure/terraform/Dockerfile`

```dockerfile
FROM hashicorp/terraform:1.6

WORKDIR /infra

# Tools for API interaction and connectivity checks
RUN apk add --no-cache netcat-openbsd curl jq

# Copy Terraform config and entrypoint
COPY . .
RUN chmod +x entrypoint.sh

# Cache providers during build (faster init at runtime)
RUN terraform init

ENTRYPOINT ["./entrypoint.sh"]
```

**`infrastructure/terraform/entrypoint.sh`:**
```bash
#!/bin/sh
set -e

echo "Waiting for Keycloak..."
until nc -z keycloak 8081; do sleep 2; done

echo "Initializing Terraform..."
terraform init -upgrade

# Auto-import existing resources if needed (idempotent)
# ... (see Exploration workspace for full import logic)

echo "Applying Terraform..."
terraform apply -auto-approve -state=/infra/state/terraform.tfstate
```

The provisioner contains its own `.tf` files (separate from the root module!) that define Keycloak realm resources using the `mrparkers/keycloak` provider.

---

## 📋 Checklist

- [ ] All Dockerfiles include `com.automining.title`, `description`, `category` labels
- [ ] Database `init.sql` creates required extensions and schemas
- [ ] Keycloak Dockerfile's build context is set to workspace root (if it needs submodule files)
- [ ] Backend Dockerfile copies all runtime artifacts (dist, node_modules, prisma, proxy)
- [ ] Frontend has an `entrypoint.sh` that generates runtime config from env vars
- [ ] Frontend nginx config proxies `/api/` to `http://backend:8000/api/`
- [ ] Provisioner Dockerfile caches `terraform init` at build time
- [ ] Provisioner entrypoint waits for dependencies before applying

---

**Next:** [06 — Local DX Setup](06-local-dx-setup.md)
