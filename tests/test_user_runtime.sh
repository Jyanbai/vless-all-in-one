#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
CFG=$(mktemp -d)
trap 'rm -rf "$CFG"' EXIT
export TMPDIR=$CFG
DB_FILE=$CFG/db.json DB_LOCK_FILE=$CFG/lock
for fn in _ss_legacy_active_users _ss_legacy_xray_settings _ss_legacy_singbox_inbound _db_lock_acquire _db_lock_release _db_apply db_get db_get_user_field db_get_users_stats db_del_user db_set_user_enabled db_set_user_quota db_set_user_routing db_update_user_traffic db_set_user_traffic db_set_user_expire_date db_set_user_alert_state gen_xray_user_routing_rules gen_xray_user_routing_outbounds gen_xray_vless_clients gen_xray_trojan_clients gen_xray_vmess_clients _instance_inbound_tag add_xray_inbound_v2 _mieru_migrate_to_v2 _mieru_valid_port; do
    source <(sed -n "/^$fn() {/,/^}/p" vless-server.sh)
done
db_exists() { return 1; }
db_ip_routing_enabled() { return 1; }
_is_valid_port() { :; }
get_xray_protocols() { echo vless-ws-notls; }
listen_addr=127.0.0.1
echo '{"inbounds":[]}' > "$CFG/config.json"
proto=vless-ws-notls
generate() {
    jq -nc --arg p "$proto" --argjson c "$1" '{xray:{($p):$c},singbox:{hy2:$c}}' > "$DB_FILE"
    local cfg
    while IFS= read -r cfg; do
        add_xray_inbound_v2 "$proto" "$cfg"
    done < <(jq -c 'if type=="array" then .[] else . end' <<< "$1")
}
case ${1:-all} in
    clear)
        echo '{"xray":{"vless":{"users":[{"name":"a","expire_date":"2020-01-01"}]}}}' > "$DB_FILE"
        ensure_expire_check_cron() { return 1; }
        db_set_user_expire_date xray vless a never
        jq -e '.xray.vless.users[0].expire_date==""' "$DB_FILE" ;;
    missing)
        ensure_expire_check_cron() { :; }
        echo '{"xray":{"vless":[{"port":443,"users":[{"name":"a"}]}]}}' > "$DB_FILE"
        cp "$DB_FILE" "$CFG/orig"
        rebuild_and_reload_xray() { touch "$CFG/reloaded"; }
        errors=0
        for op in db_del_user db_set_user_enabled db_set_user_quota db_set_user_routing db_update_user_traffic db_set_user_traffic db_set_user_expire_date db_set_user_alert_state; do
            for protocol in absent vless; do
                if "$op" xray "$protocol" gone 1 true; then echo "$op $protocol"; errors=1; fi
            done
        done
        [[ $errors == 0 && ! -f "$CFG/reloaded" ]]
        cmp "$CFG/orig" "$DB_FILE"
        db_update_user_traffic xray vless a 20
        jq -e '.xray.vless[0].users[0].used==20' "$DB_FILE" ;;
    read-vless-ws-notls|read-vmess-ws|read-trojan)
        proto=${1#read-}
        db_get_users_stats() { return 1; }
        cfg='{"port":443,"uuid":"a","password":"a","users":[{"name":"default","uuid":"a","enabled":false}]}'
        jq -nc --arg p "$proto" --argjson c "$cfg" '{xray:{($p):$c}}' > "$DB_FILE"
        if add_xray_inbound_v2 "$proto" "$cfg"; then exit 1; fi
        jq -e '.inbounds==[]' "$CFG/config.json" ;;
    ss)
        cfg='{"port":443,"method":"aes-256-gcm","password":"old","users":[{"name":"a","uuid":"new"},{"name":"off","uuid":"no","enabled":false},{"name":"over","uuid":"bad","used":10,"quota":10}]}'
        proto=ss-legacy
        generate "$cfg"
        jq -e '[.inbounds[0].settings.clients[].password]==["new"]' "$CFG/config.json" ;;
    disabled)
        generate '{"port":443,"uuid":"a","users":[{"name":"default","uuid":"a","enabled":false}]}'
        jq -e '.inbounds[0].settings.clients==[]' "$CFG/config.json"
        [[ $(db_get_user_field xray "$proto" default enabled) == false ]] ;;
    vmess-ws|trojan)
        proto=$1
        generate '[{"port":443,"uuid":"a","password":"a"},{"port":444,"uuid":"b","password":"b"}]'
        jq -e '[.inbounds[].settings.clients|map(.id // .password)]==[["a"],["b"]]' "$CFG/config.json" ;;
    routing)
        generate '{"port":443,"uuid":"a","users":[{"name":"a","uuid":"a","routing":"chain:x","expire_date":"2099-01-01"},{"name":"b","uuid":"b","routing":"warp","enabled":false}]}'
        gen_xray_user_routing_rules | jq -e 'length==1 and .[0].outboundTag=="chain-x-prefer-ipv4"'
        [[ $(gen_xray_user_routing_outbounds) == chain:x ]] ;;
    singbox)
        generate '{"port":443,"uuid":"a","users":[{"name":"default","uuid":"a"}]}'
        rebuild_and_reload_singbox() { touch "$CFG/reloaded"; }
        db_set_user_enabled singbox hy2 default false
        [[ -f "$CFG/reloaded" ]] ;;
    mieru)
        _mieru_today() { echo 2026-01-01; }
        _mieru_legacy_settings() { echo '{}'; }
        _mieru_validate_schema_v2() { :; }
        _mieru_bindings_overlap() { return 1; }
        _mieru_migrate_to_v2 '{"port":4444,"users":[{"name":"a","password":"x","enabled":false}]}' |
            jq -e '.[0].users[0].enabled==false' ;;
    all) for k in ss read-vless-ws-notls read-vmess-ws read-trojan clear missing disabled vmess-ws trojan routing singbox mieru; do bash "$0" "$k"; done; exit 0 ;;
esac
echo "PASS $1"
