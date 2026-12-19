#!/bin/sh
# Loads the schema into a throwaway PostgreSQL container and runs schema/checks.sql.
# Nothing is mounted, no port is opened, and the container is removed at the end.
#   sh schema/check.sh                 uses postgres:16-alpine
#   sh schema/check.sh postgres:17     any image from version 15 up
set -eu
cd "$(dirname "$0")"
image="${1:-postgres:16-alpine}"
box=$(docker run --rm -d --network none -e POSTGRES_HOST_AUTH_METHOD=trust "$image")
trap 'docker stop "$box" >/dev/null' EXIT

# -h 127.0.0.1 waits for the real server, not the temporary one used for setup
tries=0
until docker exec "$box" pg_isready -q -h 127.0.0.1 -U postgres; do
  tries=$((tries + 1))
  [ "$tries" -lt 60 ] || { echo "PostgreSQL did not start"; exit 1; }
  sleep 1
done

docker exec "$box" psql -h 127.0.0.1 -U postgres -Atc "SELECT 'PostgreSQL ' || current_setting('server_version')"
cat 01_tables.sql 02_triggers.sql 03_row_security.sql checks.sql |
  docker exec -i "$box" psql -h 127.0.0.1 -U postgres -v ON_ERROR_STOP=1 -qAt 2>&1 |
  sed -e 's/^NOTICE:  //' -e '/^$/d' -e '/^[0-9]*$/d' | tee /dev/stderr | grep -q 'All schema checks passed'
