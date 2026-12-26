#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
CFG=$(mktemp -d)
trap 'rm -rf "$CFG"' EXIT
export TMPDIR=$CFG
DB_FILE=$CFG/db.json DB_LOCK_FILE=$CFG/lock
for fn in _db_lock_acquire _db_lock_release _ensure_singbox_default_users _regenerate_config check_and_disable_expired_users; do
    source <(sed -n "/^$fn() {/,/^}/p" vless-server.sh)
done
_err() { echo "$*" >&2; }
_info() { :; }
is_standalone_protocol() { return 1; }
echo '{"singbox":{"hy2":{"port":443,"password":"test"}}}' > "$DB_FILE"
cp "$DB_FILE" "$CFG/orig"
case ${1:-all} in
    atomic)
        ln "$DB_FILE" "$CFG/readers"
        _ensure_singbox_default_users
        cmp "$CFG/readers" "$CFG/orig"
        jq -e '.singbox.hy2.users[0].name=="default"' "$DB_FILE"
        [[ $(stat -c %a "$DB_FILE") == 600 ]] ;;
    lock)
        _db_lock_acquire() { return 1; }
        if _ensure_singbox_default_users; then exit 1; fi
        cmp "$DB_FILE" "$CFG/orig" ;;
    services|keys)
        is_standalone_protocol() { :; }
        generate_mieru_config() { :; }
        create_mieru_services() { [[ $fault != services ]]; }
        _mieru_list_instance_keys() { [[ $fault != keys ]]; }
        fault=$1
        if _regenerate_config xray mieru; then exit 1; fi ;;
    reload)
        echo '{}' > "$CFG/singbox.json"
        rebuild_and_reload_singbox() { return 1; }
        if _regenerate_config singbox hy2; then exit 1; fi ;;
    expiry)
        db_get_expired_users() { echo 'singbox|hy2|a|2020-01-01|-1'; }
        db_set_user_enabled() { return 1; }
        send_tg_expired_notice() { touch "$CFG/notified"; }
        rebuild_and_reload_xray() { touch "$CFG/restarted"; }
        result=$(check_and_disable_expired_users --notify)
        [[ $result == 0 && ! -e "$CFG/notified" && ! -e "$CFG/restarted" ]] ;;
    all) for k in services keys atomic lock reload expiry; do bash "$0" "$k"; done; exit 0 ;;
esac
echo "PASS $1"
