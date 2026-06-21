#!/bin/bash
# ------------------------------------------------------------------------------
# PostgreSQL entrypoint wrapper
# Injects per-service DB passwords into init SQL via envsubst.
# Each service password defaults to POSTGRES_PASSWORD if not set individually.
# ------------------------------------------------------------------------------
set -e

export APP_DB_PASSWORD="${APP_DB_PASSWORD:-$POSTGRES_PASSWORD}"
export KEYCLOAK_DB_PASSWORD="${KEYCLOAK_DB_PASSWORD:-$POSTGRES_PASSWORD}"
export CAMUNDA_DB_PASSWORD="${CAMUNDA_DB_PASSWORD:-$POSTGRES_PASSWORD}"

# Generate init SQL from template with actual passwords injected
envsubst < /docker-entrypoint-initdb.d/01-init-databases.sql.template \
         > /docker-entrypoint-initdb.d/01-init-databases.sql

# Delegate to the official entrypoint
exec docker-entrypoint.sh "$@"
