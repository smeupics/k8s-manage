#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="/home/icsadmin/k8s-manage"
INVENTORY="${REPO_DIR}/hosts.ini"
PLAYBOOK="${REPO_DIR}/security-updates.yml"
LOG_DIR="${REPO_DIR}/logs"
LOCK_FILE="${LOG_DIR}/security-updates.lock"
TIMESTAMP="$(date -u +%Y%m%d-%H%M%S)"
LOG_FILE="${LOG_DIR}/security-updates-${TIMESTAMP}.log"

mkdir -p "${LOG_DIR}"

export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
export ANSIBLE_FORCE_COLOR=false
export ANSIBLE_NOCOLOR=true
export ANSIBLE_HOST_KEY_CHECKING=false

exec 9>"${LOCK_FILE}"
if ! flock -n 9; then
  echo "[$(date -u --iso-8601=seconds)] Un'altra esecuzione e' gia' in corso, uscita." >> "${LOG_FILE}"
  exit 0
fi

{
  echo "=== Inizio security-updates: $(date -u --iso-8601=seconds) ==="
  rc=0
  ansible-playbook -i "${INVENTORY}" "${PLAYBOOK}" "$@" || rc=$?
  echo "=== Fine security-updates (rc=${rc}): $(date -u --iso-8601=seconds) ==="
} >> "${LOG_FILE}" 2>&1

ln -sfn "${LOG_FILE}" "${LOG_DIR}/latest.log"

# Pulizia log piu' vecchi di 30 giorni
find "${LOG_DIR}" -name 'security-updates-*.log' -type f -mtime +30 -delete

exit "${rc:-0}"
