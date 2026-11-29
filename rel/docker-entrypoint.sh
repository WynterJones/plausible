#!/bin/sh
set -e

if [ "$1" = 'run' ]; then
      if [ "${AUTO_MIGRATE:-false}" = 'true' ]; then
            attempt=1
            until /app/createdb.sh && /app/migrate.sh; do
                  if [ "$attempt" -ge 15 ]; then
                        echo "Database setup failed after ${attempt} attempts" >&2
                        exit 1
                  fi
                  echo "Waiting for databases before migration (attempt ${attempt}/15)..."
                  attempt=$((attempt + 1))
                  sleep 3
            done

            if [ -n "${WYNTER_OWNER_EMAIL:-}" ]; then
                  /app/bin/plausible eval "Plausible.WynterProvisioning.bootstrap_from_env()"
            fi
      fi

      exec /app/bin/plausible start

elif [ "$1" = 'db' ]; then
      exec /app/"$2".sh
 else
      exec "$@"

fi

exec "$@"
