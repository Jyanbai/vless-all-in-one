#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
CFG=$(mktemp -d)
trap 'rm -rf "$CFG"' EXIT
for name in _instance_inbound_tag add_xray_inbound_v2 _xray_prepare_upgrade _xray_validate_existing_configs; do
    source <(sed -n "/^$name() {/,/^}/p" vless-server.sh)
done
db_exists() { return 1; }
db_ip_routing_enabled() { return 1; }
_is_valid_port() { [[ $1 == 443 ]]; }
gen_xray_vless_clients() { echo '[]'; }
_err() { echo "$*" >&2; }
listen_addr=127.0.0.1
uuid=00000000-0000-4000-8000-000000000001
key=$(head -c 32 /dev/urandom | base64 | tr '+/' '-_' | tr -d '=\n')
node=$(jq -nc --arg id "$uuid" --arg key "$key"     '{port:443,uuid:$id,sni:"example.org",short_id:"deadbeef",private_key:$key}')
live=$CFG/config.json
echo '{"inbounds":[],"outbounds":[{"protocol":"freedom","tag":"direct"}]}' > "$live"
add_xray_inbound_v2 vless "$node"
validate_reality() {
    jq -e --arg id "$uuid" --arg key "$key" '
        .inbounds[0] as $in |
        $in.protocol=="vless" and $in.settings.clients[0].id==$id and
        $in.settings.clients[0].flow=="xtls-rprx-vision" and
        $in.settings.decryption=="none" and
        ($in.streamSettings | .security=="reality" and
        (.realitySettings | .privateKey==$key and .shortIds==["deadbeef"] and
        .serverNames==["example.org"] and (.target // .dest)=="example.org:443"))' "${!#}"
}
cp "$live" "$CFG/before"
_xray_prepare_upgrade validate_reality
cmp "$live" "$CFG/before"
echo 'PASS direct VLESS REALITY config unchanged on upgrade'
if [[ -n "${XRAY_BIN:-}" ]]; then
    "$XRAY_BIN" run -test -c "$live"
    echo 'PASS real Xray validation'
else
    echo 'SKIP real Xray validation (set XRAY_BIN to a local binary)'
fi
