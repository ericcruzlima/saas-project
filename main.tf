# =============================================================================
# TEMPLATE_APP Stack — Main Configuration
#
# Production artifact: Deploys the full TEMPLATE_APP stack as Docker containers.
# Uses kreuzwerker/docker provider, routed by Traefik via container labels.
# =============================================================================

# =============================================================================
# Data Sources
# =============================================================================

# External gateway network (shared with Traefik — must already exist)
data "docker_network" "gateway" {
  name = "gateway-network"
}

# =============================================================================
# Networks
# =============================================================================

# Internal network (stack-private, not exposed to Traefik)
resource "docker_network" "internal" {
  name = "${var.project_name}_internal"
}

# =============================================================================
# Volumes
# =============================================================================

resource "docker_volume" "postgres_data" {
  name = "${var.project_name}_postgres_data"
}

resource "docker_volume" "terraform_state" {
  name = "${var.project_name}_terraform_state"
}

# =============================================================================
# Images
# =============================================================================

resource "docker_image" "postgres" {
  name = "${var.registry}/template-app-db:${var.tag}"
}

resource "docker_image" "keycloak" {
  name = "${var.registry}/template-app-iam:${var.tag}"
}

resource "docker_image" "backend" {
  name = "${var.registry}/template-app-backend:${var.tag}"
}

resource "docker_image" "frontend" {
  name = "${var.registry}/template-app-frontend:${var.tag}"
}

resource "docker_image" "orchestrator" {
  name = "${var.registry}/template-app-orchestrator:${var.tag}"
}

resource "docker_image" "provisioner" {
  name = "${var.registry}/template-app-provisioner:${var.tag}"
}

# =============================================================================
# Container: PostgreSQL + PostGIS
# Internal only — NEVER on gateway network
# =============================================================================

resource "docker_container" "postgres" {
  name  = "${var.project_name}-postgres"
  image = docker_image.postgres.image_id

  env = [
    "POSTGRES_PASSWORD=${var.postgres_password}",
    "PGDATA=/var/lib/postgresql/data/pgdata",
  ]

  volumes {
    volume_name    = docker_volume.postgres_data.name
    container_path = "/var/lib/postgresql/data"
  }

  networks_advanced {
    name    = docker_network.internal.id
    aliases = ["${var.project_name}-db"]
  }

  healthcheck {
    test         = ["CMD-SHELL", "pg_isready -U postgres"]
    interval     = "10s"
    timeout      = "5s"
    retries      = 5
    start_period = "30s"
  }

  labels {
    label = "com.docker.compose.project"
    value = var.project_name
  }

  restart = "unless-stopped"

  lifecycle {
    ignore_changes = [image]
  }
}

# =============================================================================
# Container: Keycloak
# On BOTH networks (gateway for Traefik routing, internal for DB access)
# =============================================================================

resource "docker_container" "keycloak" {
  name  = "${var.project_name}-keycloak"
  image = docker_image.keycloak.image_id

  command = [
    "start",
    "--hostname-url=https://${var.domain}/auth",
    "--hostname-admin-url=https://${var.domain}/auth",
    "--hostname-strict=false",
    "--http-relative-path=/auth",
    "--http-enabled=true",
    "--proxy=edge",
    "--health-enabled=true",
  ]

  env = [
    "KC_DB=postgres",
    "KC_DB_URL=jdbc:postgresql://${var.project_name}-db:5432/keycloak",
    "KC_DB_USERNAME=keycloak",
    "KC_DB_PASSWORD=${var.postgres_password}",
    "KEYCLOAK_ADMIN=${var.keycloak_admin_user}",
    "KEYCLOAK_ADMIN_PASSWORD=${var.keycloak_admin_password}",
    "KC_HEALTH_ENABLED=true",
  ]

  networks_advanced {
    name    = docker_network.internal.id
    aliases = ["${var.project_name}-iam"]
  }

  networks_advanced {
    name = data.docker_network.gateway.id
  }

  labels {
    label = "traefik.enable"
    value = "true"
  }
  labels {
    label = "traefik.http.routers.${var.project_name}-keycloak.rule"
    value = "Host(`${var.domain}`) && PathPrefix(`/auth`)"
  }
  labels {
    label = "traefik.http.routers.${var.project_name}-keycloak.entrypoints"
    value = "websecure"
  }
  labels {
    label = "traefik.http.routers.${var.project_name}-keycloak.tls"
    value = "true"
  }
  labels {
    label = "traefik.http.routers.${var.project_name}-keycloak.tls.certresolver"
    value = "letsencrypt"
  }
  labels {
    label = "traefik.http.services.${var.project_name}-keycloak.loadbalancer.server.port"
    value = "8080"
  }
  labels {
    label = "com.docker.compose.project"
    value = var.project_name
  }

  depends_on = [docker_container.postgres]

  healthcheck {
    test         = ["CMD-SHELL", "exec 3<>/dev/tcp/localhost/8080 && echo -e 'GET /auth/health/ready HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n' >&3 && cat <&3 | head -1 | grep -q '200 OK'"]
    interval     = "15s"
    timeout      = "5s"
    retries      = 10
    start_period = "60s"
  }

  restart = "unless-stopped"

  lifecycle {
    ignore_changes = [image]
  }
}

# =============================================================================
# Container: Backend (Spring Boot)
# On BOTH networks (gateway for Traefik routing, internal for DB/service access)
# =============================================================================

resource "docker_container" "backend" {
  name  = "${var.project_name}-backend"
  image = docker_image.backend.image_id

  command = [
    "java",
    "-Dspring.profiles.active=prod",
    "-Djava.security.egd=file:/dev/./urandom",
    "-Xms256m", "-Xmx1536m", "-XX:+UseG1GC",
    "-jar", "app.jar",
  ]

  env = [
    "SPRING_PROFILES_ACTIVE=prod",
    "JAVA_OPTS=${var.backend_java_opts}",
    "SPRING_DATASOURCE_URL=jdbc:postgresql://${var.project_name}-db:5432/template_app",
    "SPRING_DATASOURCE_USERNAME=template_app",
    "SPRING_DATASOURCE_PASSWORD=${var.postgres_password}",
    "KEYCLOAK_AUTH_SERVER_URL=https://${var.domain}/auth",
    "KEYCLOAK_ISSUER_URI=https://${var.domain}/auth/realms/${var.keycloak_realm}",
    "KEYCLOAK_JWK_URI=https://${var.domain}/auth/realms/${var.keycloak_realm}/protocol/openid-connect/certs",
    "CAMUNDA_API_URL=http://${var.project_name}-orchestrator:8081/engine-rest",
    "ORCHESTRATOR_API_URL=http://${var.project_name}-orchestrator:8081",
    "ORCHESTRATOR_BASE_URL=http://${var.project_name}-orchestrator:8081",
    "APP_CORS_ALLOWED_ORIGINS=https://${var.domain},http://localhost:4200",
    "KEYCLOAK_URL=https://${var.domain}/auth",
    "KEYCLOAK_REALM=${var.keycloak_realm}",
    "KEYCLOAK_ADMIN_CLIENT_ID=template-app-backend",
    "KEYCLOAK_ADMIN_CLIENT_SECRET=${var.keycloak_backend_client_secret}",
  ]

  networks_advanced {
    name    = docker_network.internal.id
    aliases = ["${var.project_name}-backend"]
  }

  networks_advanced {
    name = data.docker_network.gateway.id
  }

  labels {
    label = "traefik.enable"
    value = "true"
  }
  labels {
    label = "traefik.http.routers.${var.project_name}-backend.rule"
    value = "Host(`${var.domain}`) && PathPrefix(`/api`)"
  }
  labels {
    label = "traefik.http.routers.${var.project_name}-backend.entrypoints"
    value = "websecure"
  }
  labels {
    label = "traefik.http.routers.${var.project_name}-backend.tls"
    value = "true"
  }
  labels {
    label = "traefik.http.routers.${var.project_name}-backend.tls.certresolver"
    value = "letsencrypt"
  }
  labels {
    label = "traefik.http.services.${var.project_name}-backend.loadbalancer.server.port"
    value = "8080"
  }
  labels {
    label = "com.docker.compose.project"
    value = var.project_name
  }

  depends_on = [docker_container.postgres, docker_container.keycloak]

  healthcheck {
    test         = ["CMD-SHELL", "wget -qO/dev/null http://localhost:8080/api/actuator/health || exit 1"]
    interval     = "15s"
    timeout      = "5s"
    retries      = 10
    start_period = "90s"
  }

  restart = "unless-stopped"

  lifecycle {
    ignore_changes = [image]
  }
}

# =============================================================================
# Container: Frontend (Angular + NGINX)
# On BOTH networks (gateway for Traefik routing, internal not strictly needed
# but kept for consistency)
# =============================================================================

resource "docker_container" "frontend" {
  name  = "${var.project_name}-frontend"
  image = docker_image.frontend.image_id

  env = [
    "KEYCLOAK_URL=https://${var.domain}/auth",
    "KEYCLOAK_REALM=${var.keycloak_realm}",
    "KEYCLOAK_CLIENT_ID=${var.keycloak_frontend_client_id}",
    "BACKEND_URL=/api",
    "ORCHESTRATOR_URL=/orchestrator/api",
  ]

  networks_advanced {
    name    = docker_network.internal.id
    aliases = ["${var.project_name}-frontend"]
  }

  networks_advanced {
    name = data.docker_network.gateway.id
  }

  labels {
    label = "traefik.enable"
    value = "true"
  }
  # Frontend is the catch-all route — lowest priority
  labels {
    label = "traefik.http.routers.${var.project_name}-frontend.rule"
    value = "Host(`${var.domain}`)"
  }
  labels {
    label = "traefik.http.routers.${var.project_name}-frontend.priority"
    value = "1"
  }
  labels {
    label = "traefik.http.routers.${var.project_name}-frontend.entrypoints"
    value = "websecure"
  }
  labels {
    label = "traefik.http.routers.${var.project_name}-frontend.tls"
    value = "true"
  }
  labels {
    label = "traefik.http.routers.${var.project_name}-frontend.tls.certresolver"
    value = "letsencrypt"
  }
  labels {
    label = "traefik.http.services.${var.project_name}-frontend.loadbalancer.server.port"
    value = "80"
  }
  labels {
    label = "com.docker.compose.project"
    value = var.project_name
  }

  healthcheck {
    test         = ["CMD-SHELL", "wget -qO/dev/null http://127.0.0.1:80/ || exit 1"]
    interval     = "10s"
    timeout      = "3s"
    retries      = 5
    start_period = "15s"
  }

  restart = "unless-stopped"

  lifecycle {
    ignore_changes = [image]
  }
}

# =============================================================================
# Container: Orchestrator (Camunda BPM)
# On BOTH networks. Uses SPRING_PROFILES_ACTIVE=prod (context-path: /)
# Traefik strips /orchestrator/api prefix — see development-journal.md
# =============================================================================

resource "docker_container" "orchestrator" {
  name  = "${var.project_name}-orchestrator"
  image = docker_image.orchestrator.image_id

  command = [
    "java",
    "-Dspring.profiles.active=prod",
    "-Djava.security.egd=file:/dev/./urandom",
    "-Xms256m", "-Xmx768m",
    "-jar", "app.jar",
  ]

  env = [
    "SPRING_PROFILES_ACTIVE=prod",
    "JAVA_OPTS=-Dspring.profiles.active=prod ${var.orchestrator_java_opts}",
    "SERVER_FORWARD_HEADERS_STRATEGY=framework",
    "SERVER_TOMCAT_REMOTEIP_REMOTE_IP_HEADER=X-Forwarded-For",
    "SERVER_TOMCAT_REMOTEIP_PROTOCOL_HEADER=X-Forwarded-Proto",
    "SPRING_DATASOURCE_URL=jdbc:postgresql://${var.project_name}-db:5432/camunda?currentSchema=process",
    "SPRING_DATASOURCE_USERNAME=camunda",
    "SPRING_DATASOURCE_PASSWORD=${var.postgres_password}",
    "CAMUNDA_BPM_DATABASE_SCHEMA_NAME=process",
    "CAMUNDA_BPM_DATABASE_TABLE_PREFIX=process.",
    "CAMUNDA_BPM_DATABASE_SCHEMA_UPDATE=true",
    "SPRING_JPA_PROPERTIES_HIBERNATE_DEFAULT_SCHEMA=process",
    "KEYCLOAK_URL=http://${var.project_name}-iam:8080/auth",
    "KEYCLOAK_REALM=${var.keycloak_realm}",
    "KEYCLOAK_CLIENT_ID=camunda-identity-service",
    "KEYCLOAK_CLIENT_SECRET=${var.keycloak_camunda_client_secret}",
    "KEYCLOAK_ADMIN_URL=http://${var.project_name}-iam:8080/auth",
    # issuer-uri = public HTTPS for ID token iss-claim validation (JVM trusts Let's Encrypt)
    "SPRING_SECURITY_OAUTH2_CLIENT_PROVIDER_KEYCLOAK_ISSUER_URI=https://${var.domain}/auth/realms/${var.keycloak_realm}",
    # Explicit endpoints override discovery — server-to-server calls stay on internal HTTP
    "SPRING_SECURITY_OAUTH2_CLIENT_PROVIDER_KEYCLOAK_AUTHORIZATION_URI=https://${var.domain}/auth/realms/${var.keycloak_realm}/protocol/openid-connect/auth",
    "SPRING_SECURITY_OAUTH2_CLIENT_PROVIDER_KEYCLOAK_TOKEN_URI=http://${var.project_name}-iam:8080/auth/realms/${var.keycloak_realm}/protocol/openid-connect/token",
    "SPRING_SECURITY_OAUTH2_CLIENT_PROVIDER_KEYCLOAK_JWK_SET_URI=http://${var.project_name}-iam:8080/auth/realms/${var.keycloak_realm}/protocol/openid-connect/certs",
    "SPRING_SECURITY_OAUTH2_CLIENT_PROVIDER_KEYCLOAK_USER_INFO_URI=http://${var.project_name}-iam:8080/auth/realms/${var.keycloak_realm}/protocol/openid-connect/userinfo",
    "SPRING_SECURITY_OAUTH2_CLIENT_PROVIDER_KEYCLOAK_USER_NAME_ATTRIBUTE=preferred_username",
    "SPRING_SECURITY_OAUTH2_CLIENT_REGISTRATION_KEYCLOAK_REDIRECT_URI=https://${var.domain}/login/oauth2/code/keycloak",
    "LOGGING_LEVEL_ORG_CAMUNDA_BPM_EXTENSION_KEYCLOAK=DEBUG",
    "SPRING_MAIN_ALLOW_BEAN_DEFINITION_OVERRIDING=true",
  ]

  networks_advanced {
    name    = docker_network.internal.id
    aliases = ["${var.project_name}-orchestrator"]
  }

  networks_advanced {
    name = data.docker_network.gateway.id
  }

  labels {
    label = "traefik.enable"
    value = "true"
  }

  # ---- Router 1: /orchestrator/api/* → strip prefix → / ----
  labels {
    label = "traefik.http.routers.${var.project_name}-orchestrator-api.rule"
    value = "Host(`${var.domain}`) && PathPrefix(`/orchestrator/api`)"
  }
  labels {
    label = "traefik.http.routers.${var.project_name}-orchestrator-api.entrypoints"
    value = "websecure"
  }
  labels {
    label = "traefik.http.routers.${var.project_name}-orchestrator-api.tls"
    value = "true"
  }
  labels {
    label = "traefik.http.routers.${var.project_name}-orchestrator-api.tls.certresolver"
    value = "letsencrypt"
  }
  labels {
    label = "traefik.http.middlewares.${var.project_name}-orch-strip.stripprefix.prefixes"
    value = "/orchestrator/api"
  }
  labels {
    label = "traefik.http.routers.${var.project_name}-orchestrator-api.middlewares"
    value = "${var.project_name}-orch-strip"
  }
  labels {
    label = "traefik.http.services.${var.project_name}-orchestrator.loadbalancer.server.port"
    value = "8081"
  }

  # ---- Router 2: /camunda, /engine-rest, /login (direct Camunda webapp paths) ----
  labels {
    label = "traefik.http.routers.${var.project_name}-orchestrator-direct.rule"
    value = "Host(`${var.domain}`) && (PathPrefix(`/camunda`) || PathPrefix(`/engine-rest`) || PathPrefix(`/login`) || PathPrefix(`/oauth2`))"
  }
  labels {
    label = "traefik.http.routers.${var.project_name}-orchestrator-direct.entrypoints"
    value = "websecure"
  }
  labels {
    label = "traefik.http.routers.${var.project_name}-orchestrator-direct.tls"
    value = "true"
  }
  labels {
    label = "traefik.http.routers.${var.project_name}-orchestrator-direct.tls.certresolver"
    value = "letsencrypt"
  }
  labels {
    label = "traefik.http.routers.${var.project_name}-orchestrator-direct.service"
    value = "${var.project_name}-orchestrator"
  }
  labels {
    label = "com.docker.compose.project"
    value = var.project_name
  }

  depends_on = [docker_container.postgres, docker_container.keycloak]

  healthcheck {
    test         = ["CMD-SHELL", "wget -qO/dev/null http://127.0.0.1:8081/actuator/health || exit 1"]
    interval     = "15s"
    timeout      = "5s"
    retries      = 15
    start_period = "120s"
  }

  restart = "unless-stopped"

  lifecycle {
    ignore_changes = [image]
  }
}

# =============================================================================
# Container: Keycloak Provisioner (One-Shot)
# Configures realm, clients, roles, groups via Terraform + mrparkers/keycloak
# =============================================================================

resource "docker_container" "provisioner" {
  name  = "${var.project_name}-provisioner"
  image = docker_image.provisioner.image_id

  attach   = true
  must_run = false

  labels {
    label = "com.docker.compose.project"
    value = var.project_name
  }

  env = [
    "TF_VAR_keycloak_url=http://${var.project_name}-iam:8080/auth",
    "TF_VAR_keycloak_admin_user=${var.keycloak_admin_user}",
    "TF_VAR_keycloak_admin_password=${var.keycloak_admin_password}",
    "TF_VAR_domain=${var.domain}",
    "TF_VAR_realm_name=${var.keycloak_realm}",
    "TF_VAR_camunda_client_secret=${var.keycloak_camunda_client_secret}",
    "TF_VAR_backend_client_secret=${var.keycloak_backend_client_secret}",
    "TF_VAR_admin_password=${var.keycloak_default_user_password}",
    "TF_VAR_enable_default_group=${var.keycloak_enable_default_group}",
    "TF_VAR_ms_tenant_id=${var.ms_tenant_id}",
    "TF_VAR_ms_client_id=${var.ms_client_id}",
    "TF_VAR_ms_client_secret=${var.ms_client_secret}",
    "TF_VAR_tls_insecure_skip_verify=true",
    "KEYCLOAK_URL=http://${var.project_name}-iam:8080/auth",
  ]

  volumes {
    volume_name    = docker_volume.terraform_state.name
    container_path = "/workspace/terraform.tfstate.d"
  }

  networks_advanced {
    name = docker_network.internal.id
  }

  depends_on = [docker_container.keycloak]

  lifecycle {
    ignore_changes = [image]
  }
}
