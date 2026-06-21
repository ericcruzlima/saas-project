# =============================================================================
# TEMPLATE_APP Keycloak Provisioner — Provider Configuration
# =============================================================================

terraform {
  required_version = ">= 1.5"

  required_providers {
    keycloak = {
      source  = "mrparkers/keycloak"
      version = "~> 4.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.0"
    }
  }
}

provider "keycloak" {
  client_id = "admin-cli"
  url       = var.keycloak_url
  username  = var.keycloak_admin_user
  password  = var.keycloak_admin_password

  # Required for self-signed certs in local dev
  tls_insecure_skip_verify = var.tls_insecure_skip_verify
}
