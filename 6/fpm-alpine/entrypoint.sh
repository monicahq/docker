#!/bin/bash

set -Eeo pipefail

# set environment variables with docker secrets in /run/secrets/*
supportedSecrets=( "DB_PASSWORD"
                   "DATABASE_URL"
                   "APP_KEY"
                   "MAIL_PASSWORD"
                   "REDIS_PASSWORD"
                   "AWS_ACCESS_KEY_ID"
                   "AWS_SECRET_ACCESS_KEY"
                   "AWS_KEY"
                   "AWS_SECRET"
                   "LOCATION_IQ_API_KEY"
                   "WEATHERAPI_KEY"
                   "MAPBOX_API_KEY"
                  )

for secret in "${supportedSecrets[@]}"; do
    envFile="${secret}_FILE"
    if [[ -n "${!envFile}" ]] && [[ -f "${!envFile}" ]]; then
        val="$(< "${!envFile}")"
        export "${secret}"="$val"
        echo "${secret} environment variable was set by secret ${envFile}"
    fi
done

if expr "$1" : "apache" 1>/dev/null || [[ "$1" = "php-fpm" ]]; then

    # Ensure storage directories are present
    mkdir -p storage/{logs,app/public,framework/views,framework/cache,framework/sessions}

    if [[ "${DB_CONNECTION:-sqlite}" == "sqlite" ]]; then
        database_path="${DB_DATABASE:-database/database.sqlite}"
        if [[ ! -f "$database_path" ]]; then
            echo "Creating sqlite database at ${database_path} — make sure it will be saved in a persistent volume."
            touch "$database_path"
        fi
    fi

    if [[ -z "${APP_KEY:-}" ]]; then
        php artisan key:generate --no-interaction
        key=$(grep APP_KEY .env | cut -c 9-)
        echo "APP_KEY generated: $key — save it for later usage."
    else
        echo "APP_KEY already set."
    fi

    # compose waits for the healthcheck of the database before it starts this container. A plain
    # `docker run` does not, so wait here as well rather than fall over on the first query.
    attempt=1
    until php artisan db:show > /dev/null 2>&1; do
        if [[ "${attempt}" -ge 30 ]]; then
            echo "The database did not answer after ${attempt} attempts. Giving up."
            exit 1
        fi

        attempt=$((attempt + 1))
        sleep 2
    done

    # The database step comes first, against the order the command itself runs the two in. Caching the
    # configuration is refused while the cache table is missing, and on a database nobody has migrated
    # yet, that table only appears once the migrations have run.
    php artisan monica:setup --deploy --force -vvv
    php artisan monica:setup --build --force -vvv

fi

exec "$@"
