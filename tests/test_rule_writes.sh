#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
CFG=$(mktemp -d)
trap 'rm -rf "$CFG"' EXIT
DB_FILE=$CFG/db.json DB_LOCK_FILE=$CFG/lock
for fn in _db_lock_acquire _db_lock_release _db_apply _db_routing_rule_outbound_ok db_add_routing_rule db_del_routing_rule cleanup_legacy_access_restriction_rules enable_access_restriction disable_access_restriction; do
    source <(sed -n "/^$fn() {/,/^}/p" vless-server.sh)
done
echo '{"routing_rules":[{"id":"keep","type":"all","outbound":"direct"}]}' > "$DB_FILE"
cp "$DB_FILE" "$CFG/orig"
date() { echo 123; }
_err() { echo "$*" >&2; }
_ok() { :; }
_line() { :; }
_header() { :; }
_pause() { :; }
sleep() { :; }
get_singbox_protocols() { :; }
_regenerate_proxy_configs() { touch "$CFG/applied"; }
W='' D='' NC=''
case ${1:-all} in
    duplicate)
        db_add_routing_rule custom block a.example
        db_add_routing_rule custom block b.example
        db_del_routing_rule "$(jq -r '.routing_rules[] | select(.domains=="a.example").id' "$DB_FILE")"
        jq -e '[.routing_rules[].domains]|index("b.example")!=null' "$DB_FILE" ;;
    empty)
        if db_add_routing_rule all chain: ""; then exit 1; fi
        if db_add_routing_rule custom balancer: a.example; then exit 1; fi
        cmp "$CFG/orig" "$DB_FILE" ;;
    enable|disable)
        _db_apply() { return 1; }
        if "${1}_access_restriction" <<< y >/dev/null; then exit 1; fi
        cmp "$CFG/orig" "$DB_FILE"
        [[ ! -f "$CFG/applied" ]] ;;
    success)
        enable_access_restriction <<< y >/dev/null
        jq -e '[.routing_rules[].id]|sort==["keep","restrict-btpt-tracker","restrict-cn-geoip","restrict-cn-geosite"]' "$DB_FILE"
        disable_access_restriction
        jq -e '[.routing_rules[].id]==["keep"]' "$DB_FILE" ;;
    all) for k in duplicate empty enable disable success; do bash "$0" "$k"; done; exit 0 ;;
esac
echo "PASS $1"
