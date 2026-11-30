#!/usr/bin/env bash
set -Eeuo pipefail

# Run from any directory; Compose project and .env are resolved from the repo root.
cd "$(dirname "${BASH_SOURCE[0]}")/.."

command -v docker >/dev/null || { echo "ERROR: docker is required." >&2; exit 1; }
docker compose config --quiet

if [[ ! -t 0 ]]; then
  echo "ERROR: Run this script interactively from a terminal." >&2
  exit 1
fi

read -r -p "InfluxDB username [admin]: " username
username="${username:-admin}"
read -r -s -p "New password: " password; printf '\n'
read -r -s -p "Confirm password: " confirm; printf '\n'

if [[ -z "$password" || "$password" != "$confirm" ]]; then
  echo "ERROR: Password is empty or confirmation does not match." >&2
  unset password confirm
  exit 1
fi
unset confirm

if ! docker compose ps --status running --quiet influxdb | grep -q .; then
  echo "ERROR: InfluxDB service must be running before reset." >&2
  unset password
  exit 1
fi

echo "This will briefly stop InfluxDB. Persistent volumes will not be removed."
read -r -p "Continue? [y/N] " answer
if [[ ! "$answer" =~ ^([yY]|[yY][eE][sS])$ ]]; then
  unset password
  echo "Cancelled."
  exit 0
fi

restart_needed=0
restart_service() {
  if (( restart_needed )); then
    echo "Starting InfluxDB..."
    docker compose up -d influxdb || echo "WARNING: Could not restart InfluxDB; start it manually with: docker compose up -d influxdb" >&2
    restart_needed=0
  fi
}
trap restart_service EXIT

docker compose stop influxdb
restart_needed=1

# The recovery command updates the persisted user record in the mounted Bolt database.
# The password is passed as a CLI argument and may briefly be visible to local root.
docker compose run --rm --no-deps --entrypoint influxd influxdb \
  recovery user update \
  --bolt-path /var/lib/influxdb2/influxd.bolt \
  --username "$username" \
  --password "$password"

unset password
docker compose up -d influxdb
restart_needed=0
trap - EXIT

echo "Password reset completed. Update INFLUXDB_PASSWORD in .env to keep bootstrap settings in sync."
echo "This does not rotate INFLUXDB_ADMIN_TOKEN."
