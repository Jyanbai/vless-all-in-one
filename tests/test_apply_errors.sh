#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
CFG=$(mktemp -d)
trap 'rm -rf "$CFG"' EXIT
export TMPDIR=$CFG
DB_FILE=$CFG/db.json
echo '{}' > "$DB_FILE"
for fn in _enforce_user_quotas _sync_all_user_traffic_unlocked configure_direct_outbound _regenerate_proxy_configs; do
    source <(sed -n "/^$fn() {/,/^}/p" vless-server.sh)
done
_err() { echo "$*" >&2; }
_info() { :; }
_ok() { :; }
_header() { :; }
_line() { :; }
_item() { :; }
_warn() { :; }
W='' G='' D='' NC=''
check_monthly_traffic_reset() { :; }
check_daily_report() { :; }
_ensure_singbox_default_users() { :; }
_pgrep() { [[ $1 == xray ]]; }
XRAY_API_PORT=1234
xray() { echo '{"stat":[{"name":"user>>>a@vless>>>traffic>>>uplink","value":10}]}'; }
tg_get_config() { echo 80; }
db_list_protocols() { echo vless; }
is_standalone_protocol() { return 1; }
db_list_users() { echo a; }
db_update_user_traffic() { [[ $fault != traffic ]]; }
db_get_user_field() { echo 10; }
db_get_user_alert_state() { echo false; }
db_set_user_enabled() { [[ $fault != quota ]]; }
db_set_user_alert_state() { touch "$CFG/notified"; }
tg_send_over_quota() { touch "$CFG/notified"; }
generate_xray_config() { touch "$CFG/generated"; }
svc() { touch "$CFG/restart"; }
mark_traffic_sync_result() { echo "$1" > "$CFG/result"; }
fault=${1:-all}
case $fault in
    traffic|quota)
        if _sync_all_user_traffic_unlocked; then exit 1; fi
        [[ $(cat "$CFG/result") != ok && ! -e "$CFG/notified" && ! -e "$CFG/restart" ]] ;;
    success)
        _sync_all_user_traffic_unlocked
        [[ $(cat "$CFG/result") == ok && -e "$CFG/notified" && ! -e "$CFG/generated" ]] ;;
    restriction)
        source <(sed -n '/^disable_access_restriction() {/,/^}/p' vless-server.sh)
        db_del_routing_rule() { :; }
        cleanup_legacy_access_restriction_rules() { :; }
        _pause() { :; }
        _ok() { touch "$CFG/success"; }
        _regenerate_proxy_configs() { return 1; }
        if disable_access_restriction; then exit 1; fi
        [[ ! -e "$CFG/success" ]] ;;
    direct)
        mkdir "$CFG/direct_ip_version"
        _regenerate_proxy_configs() { touch "$CFG/generated"; }
        if configure_direct_outbound <<< 1 >/dev/null; then exit 1; fi
        [[ ! -e "$CFG/generated" ]] ;;
    xray|singbox)
        get_xray_protocols() { return 1; }
        get_singbox_protocols() { return 1; }
        _mieru_chain_needs_xray_bridge() { return 1; }
        if _regenerate_proxy_configs "$fault"; then exit 1; fi ;;
    dependent)
        get_xray_protocols() { echo vless; }
        get_singbox_protocols() { :; }
        db_exists() { :; }
        _smart_apply_core() { return 1; }
        _mieru_chain_needs_xray_bridge() { :; }
        _smart_apply_mieru_instances() { touch "$CFG/applied"; }
        if _regenerate_proxy_configs all; then exit 1; fi
        [[ ! -e "$CFG/applied" ]] ;;
    all) for k in xray singbox traffic quota success direct dependent restriction; do bash "$0" "$k"; done; exit 0 ;;
esac
echo "PASS $fault"
