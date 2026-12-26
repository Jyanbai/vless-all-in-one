#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
CFG=$(mktemp -d)
trap 'rm -rf "$CFG"' EXIT
for fn in db_get_all_protocols filter_installed _update_core_to_version _mieru_any_live_config_invalid _mieru_foreach_svc; do
    source <(sed -n "/^$fn() {/,/^}/p" vless-server.sh | sed "s|/usr/local/bin|$CFG|g")
done
get_installed_protocols() { echo vless; }
_err() { echo "$*" >&2; }
_ok() { :; }
_get_core_version() { echo unknown; }
_mieru_list_instance_keys() { return 1; }
_check_core_update_deps() { :; }
_confirm_core_update() { :; }
_backup_core_binary() { touch "$CFG/backup"; }
_core_unit_running() { return 1; }
_restore_core_services() { :; }
mock_install() { touch "$CFG/install"; }
case ${1:-all} in
    corrupt)
        DB_FILE=$CFG/db.json
        set +o pipefail
        for input in '' '{' '{"xray":{"vless":{}},"singbox":false}'; do
            echo "$input" > "$DB_FILE"
            if db_get_all_protocols; then exit 1; fi
        done
        echo '{"xray":{"vless":{}}}' > "$DB_FILE"
        [[ $(db_get_all_protocols) == vless ]] ;;
    failed)
        get_installed_protocols() { return 1; }
        if filter_installed vless; then exit 1; fi ;;
    filter)
        list=$(filter_installed 'vless trojan')
        [[ $list == vless ]] ;;
    update)
        db_exists() { return 0; }
        if _update_core_to_version Mieru stable '' vless-mieru mock_install; then exit 1; fi
        [[ ! -e "$CFG/backup" && ! -e "$CFG/install" ]] ;;
    validation)
        _mieru_list_instance_keys() { echo 443; }
        _mieru_instance_config_path() { echo "$CFG/config"; }
        : > "$CFG/config"
        _mieru_validate_candidate() { return 1; }
        _mieru_any_live_config_invalid ;;
    status)
        if _mieru_foreach_svc status; then exit 1; fi ;;
    all) for item in corrupt failed filter update validation status; do bash "$0" "$item"; done; exit 0 ;;
esac
echo "PASS $1"
