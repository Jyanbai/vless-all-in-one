#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
CFG=$(mktemp -d)
trap 'rm -rf "$CFG"' EXIT
for fn in _xray_validate_existing_configs _xray_flatten_outbounds _xray_prepare_upgrade _xray_restore_upgrade_config gen_xray_chain_outbound gen_xray_warp_outbound; do
    source <(sed -n "/^$fn() {/,/^}/p" vless-server.sh)
done
_err() { echo "$*" >&2; }
_info() { :; }
check_cmd() { return 0; }
db_get_warp_mode() { echo official; }
WARP_OFFICIAL_PORT=40000
gen_xray_warp_outbound | jq -e '.settings.port==40000 and .settings.servers==null' >/dev/null
for proto in vless vmess socks http trojan shadowsocks; do
    node=$(jq -nc --arg p "$proto" '{type:$p,server:"localhost",port:1234,username:"a",password:"b",method:"test",uuid:"test"}')
    gen_xray_chain_outbound "$node" test prefer_ipv4 warp |
        jq -e '.settings.address=="localhost" and .settings.port==1234 and
          (.settings | has("servers") or has("vnext") | not) and
          .streamSettings.sockopt.dialerProxy=="warp"' >/dev/null
done
mock_new() { jq -e 'all(.outbounds[]; .settings.servers == null and .settings.vnext == null)' "${!#}"; }
mock_old() { return 0; }
live="$CFG/config.json"
cat > "$live" <<'JSON'
{"inbounds":[{"settings":{"clients":[{"id":"keep"}]}}],"outbounds":[
{"protocol":"vless","settings":{"vnext":[{"address":"a","port":443,"users":[{"id":"x","encryption":"none","flow":"xtls-rprx-vision"}]}]},"streamSettings":{"security":"reality"}},
{"protocol":"socks","settings":{"servers":[{"address":"b","port":123,"users":[{"user":"name","pass":"secret"}]}]}},
{"protocol":"freedom"}]}
JSON
cp "$live" "$CFG/orig"
_xray_prepare_upgrade mock_old
cmp "$live" "$CFG/orig"
_xray_prepare_upgrade mock_new
jq -e '.outbounds[0].settings.id=="x" and .outbounds[0].settings.flow=="xtls-rprx-vision" and
    .outbounds[0].streamSettings.security=="reality" and .outbounds[1].settings.pass=="secret" and
    .inbounds[0].settings.clients[0].id=="keep"' "$live" >/dev/null
_xray_restore_upgrade_config
cmp "$live" "$CFG/orig"
for change in '.outbounds[1].settings.servers[0].users=false' '.outbounds[1].settings.servers[0].users=[null]' '.outbounds[0].settings.vnext |= . + .' '.outbounds[1].settings.servers[0].users |= . + .' '.outbounds[0].settings.id="ambiguous"'; do
    jq "$change" "$CFG/orig" > "$live"
    cp "$live" "$CFG/before"
    if _xray_prepare_upgrade mock_new; then exit 1; fi
    cmp "$live" "$CFG/before"
done
echo 'PASS six outbound types, WARP, migration, rollback and ambiguous inputs'
