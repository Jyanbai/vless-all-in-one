#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
CFG=$(mktemp -d)
trap 'rm -rf "$CFG"' EXIT
DB_FILE=$CFG/db.json DB_LOCK_FILE=$CFG/lock
source <(sed -n '/^_db_port_key_jq=/p' vless-server.sh)
for fn in init_db _db_lock_acquire _db_lock_release _db_apply db_add_port db_remove_port db_update_port db_set_instance_outbound db_clear_instance_outbound db_migrate_mieru_service_outbound_to_instances db_get_service_outbound_mieru db_clear_service_outbound_mieru db_migrate_to_multiuser; do
    source <(sed -n "/^$fn() {/,/^}/p" vless-server.sh)
done
_err() { echo "$*" >&2; }
_ok() { :; }
echo '{"xray":{"mieru":[{"port":42}]},"service_outbound":{"mieru":"warp"}}' > "$DB_FILE"
cp "$DB_FILE" "$CFG/orig"
db_list_ports() { return 1; }
case "${1:-all}" in
    all) for item in add replace remove source verify incomplete corrupt missing read restore users; do bash "$0" "$item"; done; exit 0 ;;
    source|verify|incomplete)
        db_list_ports() { echo 42; }
        db_get_instance_outbound() { echo warp; }
        case $1 in
            source) db_get_service_outbound_mieru() { return 1; } ;;
            verify)
                jq() {
                    if [[ $1 == -r && $2 == *service_outbound.mieru* ]] &&
                        command jq -e '.service_outbound==null' "$DB_FILE" >/dev/null; then return 1; fi
                    command jq "$@"
                } ;;
            incomplete)
                jq '.xray.mieru += [{}]' "$CFG/orig" > "$DB_FILE"
                cp "$DB_FILE" "$CFG/orig" ;;
        esac
        if db_migrate_mieru_service_outbound_to_instances; then exit 1; fi
        cmp "$DB_FILE" "$CFG/orig" ;;
    corrupt)
        for input in '' '{' 'null' '{} {}' '[]'; do
            echo "$input" > "$DB_FILE"
            if init_db; then exit 1; fi
            [[ $(cat "$DB_FILE") == "$input" ]]
        done
        cp "$CFG/orig" "$DB_FILE"
        init_db ;;
    add|replace|remove)
        YELLOW='' NC=''
        case $1 in
            add)
                # The pre-lock inventory is stale.
                if db_add_port xray mieru '{"port":42,"password":"new"}'; then exit 1; fi ;;
            replace)
                jq '.xray.mieru += [{"port":43}]' "$CFG/orig" > "$DB_FILE"
                cp "$DB_FILE" "$CFG/orig"
                if db_update_port xray mieru 42 '{"port":43}'; then exit 1; fi ;;
            remove)
                if db_remove_port xray mieru 43; then exit 1; fi ;;
        esac
        cmp "$DB_FILE" "$CFG/orig"
        db_add_port xray mieru '{"port":44}'
        db_remove_port xray mieru 44
        jq -e '.xray.mieru[0].port==42' "$DB_FILE" ;;
    missing)
        if db_update_port xray mieru 43 '{"port":44}'; then exit 1; fi
        if db_set_instance_outbound xray mieru 43 warp; then exit 1; fi
        if db_clear_instance_outbound xray mieru 43; then exit 1; fi
        cmp "$DB_FILE" "$CFG/orig"
        db_update_port xray mieru 42 '{"port_range":"44-46"}'
        db_set_instance_outbound xray mieru 44-46 direct
        db_clear_instance_outbound xray mieru 44-46 ;;
    read)
        if db_migrate_mieru_service_outbound_to_instances; then exit 1; fi
        cmp "$DB_FILE" "$CFG/orig" ;;
    restore)
        db_list_ports() { echo 42; }
        db_set_instance_outbound() { echo '{}' > "$DB_FILE"; return 1; }
        cp() { [[ "${!#}" != "$DB_FILE" ]] && command cp "$@"; }
        mv() { return 1; }
        if db_migrate_mieru_service_outbound_to_instances 2>"$CFG/log"; then exit 1; fi
        cmp "$CFG/orig" "$DB_FILE".mig-*
        grep '恢复失败' "$CFG/log" ;;
    users)
        db_list_protocols() { echo vless; }
        is_standalone_protocol() { return 1; }
        db_get_field() { echo test; }
        _db_apply() { return 1; }
        if db_migrate_to_multiuser; then exit 1; fi ;;
esac
echo "PASS $1"
