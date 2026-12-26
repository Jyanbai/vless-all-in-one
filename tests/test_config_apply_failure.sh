#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")/.."
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
CFG=$root
for fn in _smart_snapshot_config _smart_validate_config _smart_apply_core _regenerate_proxy_configs _smart_apply_selftest; do
    source <(sed -n "/^$fn() {/,/^}/p" vless-server.sh)
done
xray() { jq -e "type == \"object\"" "${!#}" >/dev/null; }
( _smart_apply_selftest )
check_cmd() { return 1; }
_err() { echo "$*" >&2; }
file=$root/config.json
echo '{}' > "$file"
generate_xray_config() { echo '{"new":true}' > "$file"; }
restarts=0
svc() {
    [[ "$1" == status ]] && return 0
    restarts=$((restarts+1))
    [[ "$(cat "$file")" == '{}' ]]
}
get_xray_protocols() { echo vless; }
_mieru_chain_needs_xray_bridge() { return 1; }
if _regenerate_proxy_configs xray; then exit 1; fi
[[ "$restarts" == 2 && "$SMART_APPLY_CHANGED" == 0 && "$(cat "$file")" == '{}' ]]
echo 'PASS failed restart restores config and propagates error'
empty() { : > "$file"; }
if _smart_apply_core xray "$file" test empty; then exit 1; fi
[[ "$(cat "$file")" == '{}' ]]
svc() { return 1; }
_smart_apply_core xray "$file" test generate_xray_config if_running
[[ "$SMART_APPLY_CHANGED" == 1 ]]
rm "$file"
broken() { echo partial > "$file"; return 1; }
if _smart_apply_core xray "$file" test broken; then exit 1; fi
[[ -z "$(ls -A "$root")" ]]
echo 'PASS invalid config, stopped service and failed first generation'
echo '{}' > "$file"
_smart_snapshot_config() { return 1; }
if _smart_apply_core xray "$file" test generate_xray_config; then exit 1; fi
[[ "$(cat "$file")" == '{}' ]]
echo 'PASS failed snapshot preserves original'
