# =============================================================================
# TEMPLATE_APP Keycloak Provisioner — Realm Configuration
#
# Terraform equivalent of the former Helm-managed realm JSON import.
# Manages the full TEMPLATE_APP Keycloak realm declaratively.
# =============================================================================

locals {
  ms_sso_enabled = var.ms_tenant_id != "" && var.ms_client_id != "" && var.ms_client_secret != ""
}

# =============================================================================
# Realm
# =============================================================================

resource "keycloak_realm" "app" {
  realm        = var.realm_name
  enabled      = true
  display_name = "TEMPLATE_APP"

  # Login settings
  login_with_email_allowed    = true
  registration_allowed        = false
  registration_email_as_username = true
  remember_me                 = true
  reset_password_allowed      = true
  edit_username_allowed       = false
  verify_email                = false

  # SSL
  ssl_required = "external"

  # Brute force protection
  security_defenses {
    brute_force_detection {
      permanent_lockout              = false
      max_login_failures             = 5
      max_failure_wait_seconds       = 900
      wait_increment_seconds         = 60
      quick_login_check_milli_seconds = 1000
      minimum_quick_login_wait_seconds = 60
      failure_reset_time_seconds     = 43200
    }
  }

  # Token lifespans
  access_token_lifespan                      = "5m"
  access_token_lifespan_for_implicit_flow    = "15m"
  sso_session_idle_timeout                   = "30m"
  sso_session_max_lifespan                   = "10h"
  offline_session_idle_timeout               = "720h"
  access_code_lifespan                       = "1m"
  access_code_lifespan_user_action           = "5m"
  access_code_lifespan_login                 = "30m"
  action_token_generated_by_admin_lifespan   = "12h"
  action_token_generated_by_user_lifespan    = "5m"

  # Internationalization
  internationalization {
    supported_locales = ["en", "pt-BR"]
    default_locale    = "pt-BR"
  }

  # Security
  default_signature_algorithm = "RS256"

  # Themes
  login_theme   = "keycloak"
  account_theme = "keycloak.v2"
  admin_theme   = "keycloak.v2"
  email_theme   = "keycloak"

  # Default client scopes (built-in scopes only — custom 'groups' added per-client)
  default_default_client_scopes = [
    "profile",
    "email",
    "roles",
    "web-origins",
    "acr",
  ]
}

# =============================================================================
# Realm Roles (9 roles)
# =============================================================================

locals {
  realm_roles = {
    "template-app-tasks"        = "Access to Tasks menu"
    "template-app-dashboard"    = "Access to Dashboard menu"
    "template-app-monthly-plan" = "Access to Monthly Plan menu"
    "template-app-polygons"     = "Access to Polygons menu"
    "template-app-drilling"     = "Access to Drilling menu"
    "template-app-blasting"     = "Access to Blasting menu"
    "template-app-valuechain"   = "Access to Value Chain menu"
    "template-app-settings"     = "Access to Settings menu (Sites, BPMN, Email)"
    "admin"             = "Legacy admin role for Camunda compatibility"
  }

  all_role_names = keys(local.realm_roles)

  # Group → Role assignments
  group_roles = {
    "camunda-admin" = ["admin"]
    "template-app-admins"   = local.all_role_names
    "template-app-planners" = ["template-app-tasks", "template-app-dashboard", "template-app-monthly-plan", "template-app-polygons", "template-app-valuechain"]
    "template-app-operators" = ["template-app-tasks", "template-app-dashboard", "template-app-drilling", "template-app-blasting"]
    "template-app-viewers"   = ["template-app-dashboard"]
  }
}

resource "keycloak_role" "realm_roles" {
  for_each = local.realm_roles

  realm_id    = keycloak_realm.app.id
  name        = each.key
  description = each.value
}

# =============================================================================
# Groups (5 operational groups + conditional default group)
# =============================================================================

resource "keycloak_group" "groups" {
  for_each = local.group_roles

  realm_id = keycloak_realm.app.id
  name     = each.key
}

resource "keycloak_group_roles" "group_role_assignments" {
  for_each = local.group_roles

  realm_id = keycloak_realm.app.id
  group_id = keycloak_group.groups[each.key].id

  role_ids = [
    for role_name in each.value : keycloak_role.realm_roles[role_name].id
  ]
}

# Conditional: /template-app-users default group (see development-journal.md)
resource "keycloak_group" "app_users" {
  count = var.enable_default_group ? 1 : 0

  realm_id = keycloak_realm.app.id
  name     = "template-app-users"
}

resource "keycloak_default_groups" "default" {
  count = var.enable_default_group ? 1 : 0

  realm_id  = keycloak_realm.app.id
  group_ids = [keycloak_group.app_users[0].id]
}

# =============================================================================
# Client Scope: groups (with group-membership mapper)
# =============================================================================

resource "keycloak_openid_client_scope" "groups" {
  realm_id               = keycloak_realm.app.id
  name                   = "groups"
  description            = "OpenID Connect scope for groups claim"
  include_in_token_scope = true
  consent_screen_text    = "Group membership"
}

resource "keycloak_openid_group_membership_protocol_mapper" "groups_mapper" {
  realm_id        = keycloak_realm.app.id
  client_scope_id = keycloak_openid_client_scope.groups.id
  name            = "group-membership"

  claim_name         = "groups"
  full_path          = false
  add_to_id_token    = true
  add_to_access_token = true
  add_to_userinfo    = true
}

# =============================================================================
# Client: template-app-frontend (Public — Authorization Code + PKCE)
# =============================================================================

resource "keycloak_openid_client" "frontend" {
  realm_id = keycloak_realm.app.id

  client_id = "template-app-frontend"
  name      = "TEMPLATE_APP Frontend Application"
  enabled   = true

  access_type                  = "PUBLIC"
  standard_flow_enabled        = true
  implicit_flow_enabled        = false
  direct_access_grants_enabled = true
  service_accounts_enabled     = false

  root_url = "https://${var.domain}"
  base_url = "/"
  valid_redirect_uris = [
    "https://${var.domain}/*",
    "http://localhost:4200/*",
  ]
  web_origins = [
    "https://${var.domain}",
    "http://localhost:4200",
  ]

  pkce_code_challenge_method = "S256"

  login_theme = "keycloak"
}

# Assign default scopes to frontend client (including custom 'groups')
resource "keycloak_openid_client_default_scopes" "frontend" {
  realm_id  = keycloak_realm.app.id
  client_id = keycloak_openid_client.frontend.id

  default_scopes = [
    "profile",
    "email",
    "roles",
    "web-origins",
    keycloak_openid_client_scope.groups.name,
  ]
}

# =============================================================================
# Client: camunda-identity-service (Confidential — Service Account + SSO)
# =============================================================================

resource "keycloak_openid_client" "camunda" {
  realm_id = keycloak_realm.app.id

  client_id   = "camunda-identity-service"
  name        = "Camunda Identity Service"
  description = "Service account for Camunda to access Keycloak users and groups, and SSO for Camunda Webapp"
  enabled     = true

  access_type                  = "CONFIDENTIAL"
  standard_flow_enabled        = true
  implicit_flow_enabled        = false
  direct_access_grants_enabled = true
  service_accounts_enabled     = true

  client_secret = var.camunda_client_secret

  root_url = "https://${var.domain}"
  base_url = "/camunda"
  valid_redirect_uris = [
    "https://${var.domain}/*",
    "http://${var.domain}/*",
    "http://localhost:8081/*",
  ]
  web_origins = [
    "https://${var.domain}",
    "http://localhost:8081",
  ]

  backchannel_logout_session_required = true

  login_theme = "keycloak"
}

# Assign default scopes to camunda client (including custom 'groups')
resource "keycloak_openid_client_default_scopes" "camunda" {
  realm_id  = keycloak_realm.app.id
  client_id = keycloak_openid_client.camunda.id

  default_scopes = [
    "profile",
    "email",
    "roles",
    "web-origins",
    keycloak_openid_client_scope.groups.name,
  ]
}

# Group membership mapper on camunda client (full path = true)
resource "keycloak_openid_group_membership_protocol_mapper" "camunda_groups" {
  realm_id  = keycloak_realm.app.id
  client_id = keycloak_openid_client.camunda.id
  name      = "oidc-group-membership-mapper"

  claim_name         = "groups"
  full_path          = true
  add_to_id_token    = true
  add_to_access_token = true
  add_to_userinfo    = true
}

# Data source for the built-in realm-management client (holds view-users role)
data "keycloak_openid_client" "realm_management" {
  realm_id  = keycloak_realm.app.id
  client_id = "realm-management"
}

# Service account role assignments for camunda
resource "keycloak_openid_client_service_account_role" "camunda_view_users" {
  realm_id                = keycloak_realm.app.id
  service_account_user_id = keycloak_openid_client.camunda.service_account_user_id
  client_id               = data.keycloak_openid_client.realm_management.id
  role                    = "view-users"

  depends_on = [keycloak_openid_client.camunda]
}

# =============================================================================
# Client: template-app-backend (Confidential — Service Account Only)
# =============================================================================

resource "keycloak_openid_client" "backend" {
  realm_id = keycloak_realm.app.id

  client_id   = "template-app-backend"
  name        = "TEMPLATE_APP Backend Service"
  description = "Backend service for TEMPLATE_APP with admin API access to manage users"
  enabled     = true

  access_type                  = "CONFIDENTIAL"
  standard_flow_enabled        = false
  implicit_flow_enabled        = false
  direct_access_grants_enabled = true
  service_accounts_enabled     = true

  client_secret = var.backend_client_secret

  full_scope_allowed = true

  login_theme = "keycloak"
}

# Service account role assignments for backend
resource "keycloak_openid_client_service_account_role" "backend_view_users" {
  realm_id                = keycloak_realm.app.id
  service_account_user_id = keycloak_openid_client.backend.service_account_user_id
  client_id               = data.keycloak_openid_client.realm_management.id
  role                    = "view-users"

  depends_on = [keycloak_openid_client.backend]
}

# =============================================================================
# Default Admin User
# =============================================================================

resource "random_password" "admin_user" {
  length           = 16
  special          = true
  override_special = "!@#$%&*"
}

locals {
  admin_password = coalesce(var.admin_password, random_password.admin_user.result)
}

resource "keycloak_user" "admin" {
  realm_id = keycloak_realm.app.id

  username       = var.admin_email
  email          = var.admin_email
  email_verified = true
  enabled        = true
  first_name     = var.admin_first_name
  last_name      = var.admin_last_name

  initial_password {
    value     = local.admin_password
    temporary = false
  }
}

# Assign admin user to groups
resource "keycloak_user_groups" "admin_groups" {
  realm_id = keycloak_realm.app.id
  user_id  = keycloak_user.admin.id

  group_ids = [
    keycloak_group.groups["camunda-admin"].id,
    keycloak_group.groups["template-app-admins"].id,
  ]
}

# Assign all realm roles to admin user
resource "keycloak_user_roles" "admin_roles" {
  realm_id = keycloak_realm.app.id
  user_id  = keycloak_user.admin.id

  role_ids = [for role in keycloak_role.realm_roles : role.id]
}

# =============================================================================
# Microsoft SSO — Identity Provider (Conditional)
# Only created when ms_tenant_id, ms_client_id, and ms_client_secret are set.
# =============================================================================

resource "keycloak_oidc_identity_provider" "microsoft" {
  count = local.ms_sso_enabled ? 1 : 0

  realm        = keycloak_realm.app.id
  alias        = "microsoft"
  display_name = "Microsoft"
  enabled      = true
  trust_email  = true
  sync_mode    = "IMPORT"

  authorization_url = "https://login.microsoftonline.com/${var.ms_tenant_id}/oauth2/v2.0/authorize"
  token_url         = "https://login.microsoftonline.com/${var.ms_tenant_id}/oauth2/v2.0/token"
  logout_url        = "https://login.microsoftonline.com/${var.ms_tenant_id}/oauth2/v2.0/logout"
  user_info_url     = "https://graph.microsoft.com/oidc/userinfo"

  client_id     = var.ms_client_id
  client_secret = var.ms_client_secret

  default_scopes = "openid profile email"

  extra_config = {
    "clientAuthMethod" = "client_secret_post"
  }
}
