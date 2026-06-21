# =============================================================================
# TEMPLATE_APP Keycloak Provisioner — Outputs
# =============================================================================

output "realm_id" {
  description = "The Keycloak realm ID"
  value       = keycloak_realm.app.id
}

output "frontend_client_id" {
  description = "The frontend client ID"
  value       = keycloak_openid_client.frontend.client_id
}

output "camunda_client_id" {
  description = "The Camunda identity service client ID"
  value       = keycloak_openid_client.camunda.client_id
}

output "backend_client_id" {
  description = "The backend service client ID"
  value       = keycloak_openid_client.backend.client_id
}

output "admin_user_id" {
  description = "The default admin user ID"
  value       = keycloak_user.admin.id
}

output "admin_user_password" {
  description = "The generated admin user password (retrieve with: terraform output -raw admin_user_password)"
  value       = local.admin_password
  sensitive   = true
}

output "ms_sso_enabled" {
  description = "Whether Microsoft SSO is configured"
  value       = local.ms_sso_enabled
  sensitive   = true
}

output "ms_redirect_uri" {
  description = "The redirect URI to configure in Azure AD (only relevant when SSO is enabled)"
  value       = local.ms_sso_enabled ? "https://${var.domain}/auth/realms/${var.realm_name}/broker/microsoft/endpoint" : "N/A — Microsoft SSO not configured"
}
