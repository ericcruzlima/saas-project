# ------------------------------------------------------------------------------
# Template App Keycloak Provisioner
# One-shot container that configures the Keycloak realm via Terraform
# using the mrparkers/keycloak provider.
# ------------------------------------------------------------------------------
FROM hashicorp/terraform:1.6

LABEL com.automining.title="template-app-provisioner"
LABEL com.automining.description="Terraform-based Keycloak realm provisioner for Template App"
LABEL com.automining.category="infrastructure"

RUN apk add --no-cache curl bash jq

WORKDIR /workspace

# Copy Terraform configuration
COPY *.tf ./
COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

# Initialize providers (cached in image layer)
RUN terraform init -backend=false

ENTRYPOINT ["/entrypoint.sh"]
