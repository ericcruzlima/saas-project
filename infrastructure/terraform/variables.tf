# =============================================================================
# TEMPLATE_APP Keycloak Provisioner — Variables
# =============================================================================

# -----------------------------------------------------------------------------
# Connection
# -----------------------------------------------------------------------------
variable "keycloak_url" {
  description = "Keycloak server URL (internal, e.g. http://keycloak:8080)"
  type        = string
}

variable "keycloak_admin_user" {
  description = "Keycloak admin username"
  type        = string
  default     = "admin"
}

variable "keycloak_admin_password" {
  description = "Keycloak admin password"
  type        = string
  sensitive   = true
}

variable "tls_insecure_skip_verify" {
  description = "Skip TLS verification (for local dev with self-signed certs)"
  type        = bool
  default     = false
}

# -----------------------------------------------------------------------------
# Domain & Realm
# -----------------------------------------------------------------------------
variable "domain" {
  description = "Public domain for the TEMPLATE_APP deployment (e.g. app.example.com)"
  type        = string
}

variable "realm_name" {
  description = "Keycloak realm name"
  type        = string
  default     = "template-app"
}

# -----------------------------------------------------------------------------
# Client Secrets
# -----------------------------------------------------------------------------
variable "camunda_client_secret" {
  description = "Client secret for camunda-identity-service"
  type        = string
  sensitive   = true
}

variable "backend_client_secret" {
  description = "Client secret for template-app-backend"
  type        = string
  sensitive   = true
}

# -----------------------------------------------------------------------------
# Default Admin User
# -----------------------------------------------------------------------------
variable "admin_email" {
  description = "Email for the default admin user"
  type        = string
  default     = "admin@automining.com.br"
}

variable "admin_first_name" {
  description = "First name for the default admin user"
  type        = string
  default     = "Admin"
}

variable "admin_last_name" {
  description = "Last name for the default admin user"
  type        = string
  default     = "TEMPLATE_APP"
}

variable "admin_password" {
  description = "Password for the default admin user. Auto-generated if empty."
  type        = string
  sensitive   = true
  default     = ""
}

# -----------------------------------------------------------------------------
# Default Group Toggle
# -----------------------------------------------------------------------------
variable "enable_default_group" {
  description = "Create /template-app-users group and set as default group for new users. See development-journal.md for context."
  type        = bool
  default     = true
}

# -----------------------------------------------------------------------------
# Microsoft SSO (Optional — Non-Obstructive)
# Leave all three empty to disable Microsoft SSO entirely.
# -----------------------------------------------------------------------------
variable "ms_tenant_id" {
  description = "Microsoft Azure AD Tenant ID (leave empty to disable SSO)"
  type        = string
  default     = ""
}

variable "ms_client_id" {
  description = "Microsoft Azure AD Application (Client) ID"
  type        = string
  default     = ""
}

variable "ms_client_secret" {
  description = "Microsoft Azure AD Client Secret"
  type        = string
  sensitive   = true
  default     = ""
}
