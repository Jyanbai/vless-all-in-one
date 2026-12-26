#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")/.."
CFG=$(mktemp -d)
trap 'rm -rf "$CFG"' EXIT
for fn in _instance_inbound_tag add_xray_inbound_v2; do
    source <(sed -n "/^$fn() {/,/^}/p" vless-server.sh)
done
db_exists() { return 1; }
db_ip_routing_enabled() { return 1; }
_is_valid_port() { [[ "$1" == 443 || "$1" == 8443 ]]; }
gen_xray_vless_clients() { echo '[]'; }
listen_addr=127.0.0.1
echo '{"inbounds":[]}' > "$CFG/config.json"
for port in 443 8443; do
    cfg=$(jq -nc --argjson p "$port" '{port:$p,uuid:"test",host:("\($p).example"),path:"/"}' 2>/dev/null)
    add_xray_inbound_v2 vless-ws-notls "$cfg"
done
jq -e '[.inbounds[] | [.port,.tag,.streamSettings.wsSettings.headers.Host]] ==
    [[443,"vless-ws-notls-443","443.example"],[8443,"vless-ws-notls-8443","8443.example"]]' "$CFG/config.json" >/dev/null
echo "PASS Xray multiport tags and host headers"
