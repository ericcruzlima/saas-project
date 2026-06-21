# 06 — Local Developer Experience Setup

> Making the monorepo cloneable and runnable in under 5 minutes with full HTTPS parity to production.

---

## Principle: Local Mirrors Production

The local environment runs the **exact same containers** as production, behind a local Traefik reverse proxy with self-signed TLS. No `localhost:3000`, no CORS hacks, no port collisions.

| Aspect | Production | Local Dev |
|--------|-----------|-----------|
| Routing | Traefik + Let's Encrypt | Traefik + self-signed certs |
| Domain | `yourdomain.com` | `dev.localhost` |
| TLS | Real certificate | Self-signed (generated at build) |
| Port binding | None (Traefik handles) | None (Traefik handles) |
| Network | `gateway-network` | `public_gateway` |
| DNS | External DNS | Docker internal DNS |

---

## Step 1: External Gateway Network

Before running the stack, create the external network that Traefik attaches to:

```bash
docker network create public_gateway
```

This is a one-time operation. The network persists across `docker compose up/down` cycles.

---

## Step 2: Local Traefik Reverse Proxy

Create `infrastructure/traefik/` with three files:

### Dockerfile

**Path:** `infrastructure/traefik/Dockerfile`

```dockerfile
FROM traefik:v2.11

# Generate self-signed certificates at build time
RUN apk add --no-cache openssl && \
    mkdir -p /etc/traefik/certs && \
    openssl req -x509 -newkey rsa:4096 -nodes \
      -keyout /etc/traefik/certs/key.pem \
      -out /etc/traefik/certs/cert.pem \
      -days 365 \
      -subj "/C=BR/ST=MG/L=BH/O=Dev/CN=dev.localhost" \
      -addext "subjectAltName=DNS:dev.localhost,DNS:*.dev.localhost"

COPY traefik.yml /etc/traefik/traefik.yml
COPY dynamic.yml /etc/traefik/dynamic.yml
```

### Static Configuration

**Path:** `infrastructure/traefik/traefik.yml`

```yaml
api:
  dashboard: true
  insecure: true        # Dashboard on :8080 (no auth, local only)

entryPoints:
  web:
    address: ":80"
    http:
      redirections:
        entryPoint:
          to: websecure
          scheme: https
  websecure:
    address: ":443"

providers:
  docker:
    exposedByDefault: false
    network: public_gateway
  file:
    filename: /etc/traefik/dynamic.yml
```

### Dynamic Configuration

**Path:** `infrastructure/traefik/dynamic.yml`

```yaml
tls:
  stores:
    default:
      defaultCertificate:
        certFile: /etc/traefik/certs/cert.pem
        keyFile: /etc/traefik/certs/key.pem
```

### Running Traefik

Traefik runs as a standalone container, **not** as part of `docker-compose.yml`:

```bash
docker build -t traefik-local ./infrastructure/traefik
docker run -d \
  --name traefik-local \
  --network public_gateway \
  -p 80:80 -p 443:443 -p 8080:8080 \
  -v /var/run/docker.sock:/var/run/docker.sock:ro \
  traefik-local
```

> **Why standalone?** Because Traefik is shared infrastructure — if you run multiple product stacks locally, they all route through the same Traefik instance on `public_gateway`.

---

## Step 3: Docker Compose File

**Path:** `docker-compose.yml` (workspace root)

```yaml
# ⚠️ LOCAL DEVELOPMENT ONLY — not the production artifact.
# Production is defined in main.tf + variables.tf.
# This file mirrors production for DX parity.

version: "3.8"

services:
  db:
    build: ./infrastructure/postgres
    environment:
      POSTGRES_USER: ${POSTGRES_USER}
      POSTGRES_PASSWORD: ${POSTGRES_PASSWORD}
      POSTGRES_DB: ${POSTGRES_DB}
    volumes:
      - postgres_data:/var/lib/postgresql/data
    networks:
      default:
        aliases:
          - db
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U ${POSTGRES_USER}"]
      interval: 10s
      timeout: 5s
      retries: 5

  keycloak:
    build:
      context: .
      dockerfile: ./infrastructure/keycloak/Dockerfile
    environment:
      KEYCLOAK_HTTP_PORT: 8081
      KEYCLOAK_ADMIN: ${KEYCLOAK_ADMIN}
      KEYCLOAK_ADMIN_PASSWORD: ${KEYCLOAK_ADMIN_PASSWORD}
      KEYCLOAK_DATABASE_HOST: db
      KEYCLOAK_DATABASE_USER: ${POSTGRES_USER}
      KEYCLOAK_DATABASE_PASSWORD: ${POSTGRES_PASSWORD}
      KEYCLOAK_DATABASE_NAME: ${POSTGRES_DB}
      KEYCLOAK_DATABASE_SCHEMA: keycloak
      KC_HTTP_RELATIVE_PATH: /auth
      KC_HOSTNAME_URL: https://dev.localhost/auth    # ← HTTPS!
      KC_PROXY: edge
    depends_on:
      db:
        condition: service_healthy
    networks:
      default:
        aliases:
          - keycloak
      public_gateway: {}
    # ⚠️ Labels MUST be at top level (not under deploy) for docker compose up
    labels:
      - "traefik.enable=true"
      - "traefik.http.routers.yourproduct-kc.rule=Host(`dev.localhost`) && PathPrefix(`/auth`)"
      - "traefik.http.routers.yourproduct-kc.entrypoints=websecure"
      - "traefik.http.routers.yourproduct-kc.tls=true"
      - "traefik.http.services.yourproduct-kc.loadbalancer.server.port=8081"

  backend:
    build:
      context: ./yourproduct-backend
    # ... env vars ...
    depends_on:
      db:
        condition: service_healthy
    networks:
      default:
        aliases:
          - backend                        # ← nginx resolves this name
      public_gateway: {}
    labels:
      - "traefik.enable=true"
      - "traefik.http.routers.yourproduct-api.rule=Host(`dev.localhost`) && PathPrefix(`/api`)"
      - "traefik.http.routers.yourproduct-api.entrypoints=websecure"
      - "traefik.http.routers.yourproduct-api.tls=true"
      - "traefik.http.services.yourproduct-api.loadbalancer.server.port=8000"

  frontend:
    build:
      context: ./yourproduct-frontend
    environment:
      KEYCLOAK_URL: https://dev.localhost/auth
      KEYCLOAK_REALM: ${KEYCLOAK_REALM}
      KEYCLOAK_CLIENT_ID: ${KEYCLOAK_CLIENT_ID_FRONTEND}
      API_URL: https://dev.localhost/api
    depends_on:
      - backend
    networks:
      default: {}
      public_gateway: {}
    labels:
      - "traefik.enable=true"
      - "traefik.http.routers.yourproduct-fe.rule=Host(`dev.localhost`)"
      - "traefik.http.routers.yourproduct-fe.entrypoints=websecure"
      - "traefik.http.routers.yourproduct-fe.tls=true"
      - "traefik.http.services.yourproduct-fe.loadbalancer.server.port=80"
      - "traefik.http.routers.yourproduct-fe.priority=1"   # Lowest priority (catch-all)

volumes:
  postgres_data:

networks:
  default:
    driver: bridge
  public_gateway:
    external: true
```

### Critical Patterns

1. **No host port bindings** — Traefik routes everything via HTTPS on `:443`
2. **Labels at service level, NOT under `deploy`** — `docker compose up` ignores `deploy.labels`
3. **Router priority** — Keycloak (`/auth`) and backend (`/api`) have higher priority than frontend (catch-all)
4. **Network aliases** — Every service's alias MUST match what other containers expect (e.g., `backend` for nginx)
5. **External `public_gateway`** — Connects services to Traefik

---

## Step 4: Environment Variables

**Path:** `.env.example`

```dotenv
# Database
POSTGRES_USER=youruser
POSTGRES_PASSWORD=yourpassword
POSTGRES_DB=yourdb

# Keycloak
KEYCLOAK_ADMIN=admin
KEYCLOAK_ADMIN_PASSWORD=admin
KEYCLOAK_REALM=myrealm
KEYCLOAK_CLIENT_ID_BACKEND=backend-service
KEYCLOAK_CLIENT_ID_FRONTEND=frontend-service
KEYCLOAK_CLIENT_SECRET=changeme

# Application
JWT_SECRET=local-dev-secret

# Email (if needed)
MAIL_FROM=noreply@example.com
MAIL_USER=
MAIL_PASS=
```

Copy to `.env` on first setup:

```bash
cp .env.example .env
# Edit .env with your values
```

> **Never commit `.env`** — it's in `.gitignore`. Only `.env.example` (with safe defaults) is versioned.

---

## Step 5: Dev Scripts

### Start Script

**Path:** `.vscode/scripts/dev_start.sh`

```bash
#!/bin/bash
set -e

# 1. Ensure gateway network exists
docker network inspect public_gateway >/dev/null 2>&1 || \
  docker network create public_gateway

# 2. Start Traefik if not running
if ! docker ps --format '{{.Names}}' | grep -q traefik-local; then
  echo "Starting Traefik..."
  docker build -t traefik-local ./infrastructure/traefik
  docker run -d \
    --name traefik-local \
    --network public_gateway \
    -p 80:80 -p 443:443 -p 8080:8080 \
    -v /var/run/docker.sock:/var/run/docker.sock:ro \
    traefik-local
fi

# 3. Start the application stack
docker compose up -d --build
echo ""
echo "Stack is starting..."
echo "  Frontend: https://dev.localhost"
echo "  Backend:  https://dev.localhost/api"
echo "  Keycloak: https://dev.localhost/auth"
echo "  Traefik:  http://localhost:8080"
```

### Stop Script

**Path:** `.vscode/scripts/dev_stop.sh`

```bash
#!/bin/bash
set -e

docker compose down

read -p "Also stop Traefik? (y/N): " -n 1 -r
echo
if [[ $REPLY =~ ^[Yy]$ ]]; then
  docker rm -f traefik-local 2>/dev/null || true
fi
```

Make executable:

```bash
chmod +x .vscode/scripts/dev_start.sh .vscode/scripts/dev_stop.sh
```

---

## Step 6: VS Code Tasks

**Path:** `.vscode/tasks.json`

```json
{
  "version": "2.0.0",
  "tasks": [
    {
      "label": "Dev: Start Stack",
      "type": "shell",
      "command": "${workspaceFolder}/.vscode/scripts/dev_start.sh",
      "problemMatcher": [],
      "group": "build",
      "presentation": {
        "reveal": "always",
        "panel": "new"
      }
    },
    {
      "label": "Dev: Stop Stack",
      "type": "shell",
      "command": "${workspaceFolder}/.vscode/scripts/dev_stop.sh",
      "problemMatcher": [],
      "group": "build",
      "presentation": {
        "reveal": "always",
        "panel": "new"
      }
    }
  ]
}
```

Run with `Ctrl+Shift+P` → `Tasks: Run Task` → `Dev: Start Stack`.

---

## Step 7: First Run Sequence

```bash
# 1. Clone the monorepo with submodules
git clone --recurse-submodules <your-repo-url>
cd your-workspace

# 2. Copy environment file
cp .env.example .env

# 3. Start everything
bash .vscode/scripts/dev_start.sh

# 4. Wait ~30 seconds, then verify
curl -k https://dev.localhost          # Frontend HTML
curl -k https://dev.localhost/api      # Backend response
curl -k https://dev.localhost/auth     # Keycloak (302 to console)

# 5. Open in browser (accept self-signed cert)
open https://dev.localhost
```

---

## 📋 Checklist

- [ ] `docker network create public_gateway` executed
- [ ] `infrastructure/traefik/` directory with Dockerfile, traefik.yml, dynamic.yml
- [ ] Traefik container builds and runs (check `docker ps | grep traefik`)
- [ ] `docker-compose.yml` has NO host port bindings (except Traefik)
- [ ] All routed services have Traefik labels at service level (not under `deploy`)
- [ ] `.env.example` committed with safe defaults
- [ ] `.env` created locally and in `.gitignore`
- [ ] Dev scripts in `.vscode/scripts/` are executable
- [ ] VS Code tasks registered in `.vscode/tasks.json`
- [ ] `curl -k https://dev.localhost` returns frontend HTML
- [ ] Traefik dashboard accessible at `http://localhost:8080`

---

**Next:** [07 — CI/CD Pipelines](07-cicd-pipelines.md)
