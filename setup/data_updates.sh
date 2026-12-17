#!/bin/bash
set -euo pipefail

mode="${1:-nightly}"
confirm="${2:-}"
exec 3>&2
if [[ -n "${MTG_DATA_UPDATE_LOG:-}" ]]; then
    exec >> "${MTG_DATA_UPDATE_LOG}" 2>&1
fi

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
app_root_source="${MTG_APP_ROOT:-${APACHE_DOCUMENT_ROOT:-${script_dir}/..}}"

if [[ ! -d "${app_root_source}" ]]; then
    echo "Application root does not exist: ${app_root_source}" >&2
    echo "Set MTG_APP_ROOT when data_updates.sh is installed outside the application tree." >&2
    exit 2
fi

app_root="$(cd -- "${app_root_source}" && pwd)"
if [[ ! -d "${app_root}/bulk" || ! -f "${app_root}/bootstrap.php" ]]; then
    echo "Application root is invalid: ${app_root}" >&2
    echo "Set MTG_APP_ROOT when data_updates.sh is installed outside the application tree." >&2
    exit 2
fi

cd "${app_root}"

run_bulk_php() {
    local script="$1"
    shift || true
    echo "[$(date -Is)] running php ./bulk/${script} $*"
    php "./bulk/${script}" "$@"
}

# Run a step without aborting the whole pipeline on failure. Independent
# jobs (snapshots, token cleanup) must not be starved by an import failure.
run_step() {
    local script="$1"
    shift || true
    if run_bulk_php "$script" "$@"; then
        echo "[$(date -Is)] step ok: ${script}"
    else
        echo "[$(date -Is)] step FAILED (continuing): ${script}" >&2
        failed_steps+=("${script}")
    fi
}

run_scryfall_updates() {
    run_bulk_php scryfall_sets.php || return $?
    if [[ "${mode}" == "weekly" ]]; then
        run_bulk_php scryfall_bulk.php all || return $?
    fi
    run_bulk_php scryfall_bulk.php default &&
        run_bulk_php scryfall_rulings.php &&
        run_bulk_php scryfall_bulk.php tags &&
        run_bulk_php scryfall_migrations.php &&
        run_bulk_php scryfall_manifest.php
}

failed_steps=()

# Write failures to the job log and to cron's original stderr when logging is enabled.
report_alert() {
    local alert="[$(date -Is)] ALERT: $*"
    echo "${alert}" >&2
    if [[ -n "${MTG_DATA_UPDATE_LOG:-}" ]]; then
        echo "${alert}" >&3
    fi
}

on_exit() {
    local status=$?
    if [[ ${status} -ne 0 ]]; then
        report_alert "data_updates.sh (${mode}) FAILED with exit status ${status}"
        report_alert "check ${MTG_DATA_UPDATE_LOG:-${LOG_ROOT:-/var/log/mtg}/cron_data_${mode}.log} and mtgapp.log"
    fi
    if [[ ${#failed_steps[@]} -gt 0 ]]; then
        report_alert "data_updates.sh (${mode}) failed steps: ${failed_steps[*]}"
    fi
}
trap on_exit EXIT

echo "[$(date -Is)] data_updates.sh started (${mode})"

case "${mode}" in
    new)
        run_bulk_php scryfall_sets.php
        run_bulk_php scryfall_bulk.php refresh
        run_bulk_php scryfall_rulings.php
        run_bulk_php scryfall_bulk.php tags
        run_bulk_php scryfall_migrations.php
        run_bulk_php scryfall_manifest.php
        run_bulk_php scryfall_sync_state.php data-backfill
        ;;
    refresh)
        if [[ "${confirm}" != "--confirm" ]]; then
            echo "refresh is destructive. Re-run as: $0 refresh --confirm" >&2
            exit 2
        fi
        run_bulk_php scryfall_reset_data.php confirm
        run_bulk_php scryfall_sets.php
        run_bulk_php scryfall_bulk.php refresh
        run_bulk_php scryfall_rulings.php
        run_bulk_php scryfall_bulk.php tags
        run_bulk_php scryfall_migrations.php
        run_bulk_php scryfall_manifest.php
        run_bulk_php scryfall_sync_state.php data-backfill
        ;;
    nightly|weekly)
        import_status=0
        run_scryfall_updates || import_status=$?
        if [[ "${mode}" == "weekly" ]]; then
            run_step weekly_exports.php
        fi
        run_step collection_snapshots.php
        run_step cleanup_tokens.php
        if [[ ${import_status} -ne 0 ]]; then
            exit "${import_status}"
        fi
        if [[ ${#failed_steps[@]} -gt 0 ]]; then
            exit 1
        fi
        ;;
    *)
        echo "Usage: $0 {new|refresh --confirm|nightly|weekly}" >&2
        exit 2
        ;;
esac

echo "[$(date -Is)] data_updates.sh completed (${mode})"
