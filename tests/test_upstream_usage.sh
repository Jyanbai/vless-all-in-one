#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
CFG=$(mktemp -d)
trap 'rm -rf "$CFG"' EXIT
export TMPDIR=$CFG
DB_FILE=$CFG/db.json DB_LOCK_FILE=$CFG/lock TRAFFIC_MONTHLY_RESET_LAST_FILE=$CFG/month
for f in xray_api_query _singbox_stat_key_for_user _db_lock_acquire _db_lock_release _db_apply db_list_protocols db_list_users db_get_user_field db_get_user_alert_state db_set_user_alert_state db_set_user_enabled db_set_user_traffic db_reset_user_traffic db_update_user_traffic reset_monthly_user_traffic _enforce_user_quotas _sync_all_user_traffic_unlocked get_all_traffic_stats _get_singbox_stat_user_mappings db_exists; do
    source <(sed -n "/^$f() {/,/^}/p" vless-server.sh)
done
cat > "$DB_FILE" <<'DATA'
{"xray":{"vless":[{"port":443,"users":[{"name":"a","quota":10,"used":15,"enabled":false,"quota_exceeded_notified":true},{"name":"b","used":2,"enabled":false,"disable_reason":"manual"},{"name":"c","enabled":false,"disable_reason":"quota","expire_date":"2000-01-01"}]}]},"singbox":{"hy2":{"port":444,"users":[{"name":"u","used":8,"enabled":true}]}}}
DATA
_ok() { :; }
_info() { :; }
_err() { echo "$*" >&2; }
_warn() { :; }
rebuild_and_reload_xray() { touch "$CFG/x"; [[ ! -f "$CFG/fail" ]]; }
rebuild_and_reload_singbox() { touch "$CFG/s"; }
_ensure_singbox_default_users() { :; }
is_standalone_protocol() { return 1; }
check_daily_report() { :; }
check_monthly_traffic_reset() { :; }
mark_traffic_sync_result() { echo "$1" > "$CFG/status"; }
tg_get_config() { echo 80; }
tg_send_over_quota() { :; }
_pgrep() { [[ $1 == xray ]]; }
XRAY_API_PORT=1
xray() { echo '{"stat":[]}'; }
singbox_stats_available() { return 1; }
case ${1:-all} in
    unsupported|sbdown|xdown|xonly)
        source <(sed -n '/^check_monthly_traffic_reset() {/,/^}/p; /^_ensure_singbox_default_users() {/,/^}/p' vless-server.sh)
        get_traffic_monthly_reset_enabled() { echo true; }
        get_traffic_monthly_reset_day() { echo 1; }
        _pgrep() { :; }
        case $1 in
            unsupported)
                singbox_api_query() { touch "$CFG/unexpected"; return 1; }
                _sync_all_user_traffic_unlocked
                [[ ! -f "$CFG/unexpected" && -s "$CFG/month" ]] ;;
            sbdown|xdown)
                singbox_stats_available() { :; }
                singbox_api_query() { [[ $2 == true && ! -f "$CFG/sbdown" ]] || return 1; echo 'user>>>hy2-u>>>traffic>>>uplink 17'; }
                xray() { [[ ! -f "$CFG/xdown" ]] || return 1; echo '{"stat":[{"name":"user>>>b@vless>>>traffic>>>uplink","value":4}]}'; }
                touch "$CFG/$1"
                if _sync_all_user_traffic_unlocked; then exit 1; fi
                [[ $(cat "$CFG/status") == api_error ]]
                if [[ $1 == sbdown ]]; then
                    jq -e '.xray.vless[0].users[1].used==0 and .singbox.hy2.users[0].used==8' "$DB_FILE"
                else
                    jq -e '.xray.vless[0].users[1].used==2 and .singbox.hy2.users[0].used==0' "$DB_FILE"
                fi
                rm "$CFG/$1"
                _sync_all_user_traffic_unlocked
                [[ -s "$CFG/month" ]]
                if [[ $1 == sbdown ]]; then
                    jq -e '.xray.vless[0].users[1].used==4 and .singbox.hy2.users[0].used==0' "$DB_FILE"
                else
                    jq -e '.xray.vless[0].users[1].used==0 and .singbox.hy2.users[0].used==17' "$DB_FILE"
                fi
                exit 0 ;;
            xonly)
                _pgrep() { [[ $1 == xray ]]; }
                echo '{"xray":{"vless":[{"port":443,"users":[{"name":"b","used":2}]}]}}' > "$DB_FILE"
                xray() { echo '{"stat":[{"name":"user>>>b@vless>>>traffic>>>uplink","value":4}]}'; }
                mkdir "$CFG/bin"
                for c in jq date flock mkdir mktemp mv rm chmod grep awk sed sort cat touch; do ln -s "$(command -v "$c")" "$CFG/bin/$c"; done
                PATH="$CFG/bin"
                _sync_all_user_traffic_unlocked
                [[ -s "$CFG/month" ]]
                jq -e '.xray.vless[0].users[0].used==0 and (has("singbox")|not)' "$DB_FILE"
                _sync_all_user_traffic_unlocked
                jq -e '.xray.vless[0].users[0].used==4' "$DB_FILE"
                exit 0 ;;
        esac
        jq -e '.xray.vless[0].users[0].used==0 and .singbox.hy2.users[0].used==0' "$DB_FILE" ;;
    mixed)
        jq '.xray.vless += [{"port":444,"users":[{"name":"a","enabled":false,"disable_reason":"manual"}]}]' "$DB_FILE" > "$CFG/tmp"
        mv "$CFG/tmp" "$DB_FILE"
        db_reset_user_traffic xray vless a
        jq -e '.xray.vless[0].users[0].enabled and .xray.vless[1].users[0].enabled==false' "$DB_FILE" ;;
    resume)
        db_reset_user_traffic xray vless a
        jq -e '.xray.vless[0].users[0] | .enabled and .used==0 and (.quota_exceeded_notified!=true)' "$DB_FILE"
        [[ -f "$CFG/x" ]] ;;
    monthly)
        touch "$CFG/fail"
        if reset_monthly_user_traffic; then exit 1; fi
        [[ ! -f "$TRAFFIC_MONTHLY_RESET_LAST_FILE" ]]
        db_update_user_traffic xray vless b 5
        rm "$CFG/fail"
        reset_monthly_user_traffic
        jq -e '.singbox.hy2.users[0].used==0 and (.xray.vless[0].users | .[0].enabled and .[1].enabled==false and .[1].used==5 and .[2].enabled==false)' "$DB_FILE"
        [[ -s "$TRAFFIC_MONTHLY_RESET_LAST_FILE" ]] ;;
    quota)
        jq '.xray.vless[0].users[0].enabled=true' "$DB_FILE" > "$CFG/tmp"; mv "$CFG/tmp" "$DB_FILE"
        touch "$CFG/fail"
        if _sync_all_user_traffic_unlocked; then exit 1; fi
        rm "$CFG/fail" "$CFG/x"
        _sync_all_user_traffic_unlocked
        [[ -f "$CFG/x" ]]
        jq -e '.xray.vless[0].users[0].enabled==false' "$DB_FILE" ;;
    history)
        source <(sed -n '/^_sync_traffic_now() {/,/^}/p' vless-server.sh)
        _header() { :; }
        _line() { :; }
        _dline() { :; }
        W='' NC='' D='' C='' G='' Y='' R=''
        _pgrep() { [[ $1 == sing-box ]]; }
        sync_all_user_traffic() { :; }
        format_bytes() { echo "$1"; }
        get_protocol_name() { echo "$1"; }
        db_get_users_stats() { echo "saved|x|52|0|true|443|"; }
        db_list_protocols() { if [[ $1 == xray ]]; then echo vless; fi; }
        _sync_traffic_now | grep 'saved: 52' ;;
    realtime)
        data=$(get_all_traffic_stats)
        grep -F 'vless|b|0|0|0' <<< "$data"
        grep -F 'hy2|u||||统计不可用' <<< "$data" ;;
    sync)
        _pgrep() { [[ $1 == sing-box ]]; }
        singbox_stats_available() { :; }
        singbox_api_query() { [[ $2 == true ]] || return 1; echo 'user>>>hy2-u>>>traffic>>>uplink 3'; }
        _sync_all_user_traffic_unlocked
        jq -e '.singbox.hy2.users[0].used==11' "$DB_FILE"
        singbox_api_query() { return 1; }
        if _sync_all_user_traffic_unlocked; then exit 1; fi ;;
    all) for t in unsupported sbdown xdown xonly history mixed resume monthly quota realtime sync; do bash "$0" "$t"; done; exit 0 ;;
esac
echo "PASS $1"
