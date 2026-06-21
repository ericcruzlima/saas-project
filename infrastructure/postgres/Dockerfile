# ------------------------------------------------------------------------------
# PostgreSQL + PostGIS for Template App
# Provides three databases: template_app, keycloak, camunda
# ------------------------------------------------------------------------------
FROM postgis/postgis:15-3.4-alpine

LABEL com.automining.title="template-app-db"
LABEL com.automining.description="PostgreSQL + PostGIS database for Template App platform"
LABEL com.automining.category="infrastructure"

RUN apk add --no-cache gettext

COPY init.sql.template /docker-entrypoint-initdb.d/01-init-databases.sql.template
COPY entrypoint.sh /usr/local/bin/app-entrypoint.sh
RUN chmod +x /usr/local/bin/app-entrypoint.sh

ENTRYPOINT ["app-entrypoint.sh"]
CMD ["postgres"]
