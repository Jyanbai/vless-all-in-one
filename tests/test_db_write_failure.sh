#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")/.."
CFG=$(mktemp -d)
trap 'rm -rf "$CFG"' EXIT
DB_FILE="$CFG/db.json"
DB_LOCK_FILE="$CFG/.db.lock"
for fn in _db_lock_acquire _db_lock_release _db_apply _db_touch db_add init_db; do
    source <(sed -n "/^$fn() {/,/^}/p" vless-server.sh)
done
_err() { echo "$*" >&2; }
_sync_tunnel_config() { touch "$CFG/synced"; }
init_db
_db_touch
cp "$DB_FILE" "$CFG/orig"
for filter in empty '., .' null '[]' 'error("abort")'; do
    if _db_apply "$filter"; then exit 1; fi
    cmp "$CFG/orig" "$DB_FILE"
done
echo 'PASS database rejects empty, multiple and non-object results'
echo broken > "$DB_FILE"
if db_add xray vless '{"port":443}'; then exit 1; fi
[[ ! -f "$CFG/synced" && "$(cat "$DB_FILE")" == broken ]]
cp "$CFG/orig" "$DB_FILE"
db_add xray vless '{"port":443}'
jq -e '.xray.vless.port == 443 and .meta.updated != null' "$DB_FILE" >/dev/null
[[ -f "$CFG/synced" ]]
echo 'PASS database failure skips sync and next write succeeds'
source <(sed -n '/^register_protocol() {/,/^}/p' vless-server.sh)
_is_valid_port() { return 0; }
is_protocol_installed() { return 1; }
db_add() { return 1; }
db_update_port() { return 1; }
db_add_port() { return 1; }
_mieru_validate_schema_v2() { return 0; }
CYAN='' NC=''
db_get_instance_outbound() { return 1; }
SINGBOX_PROTOCOLS='' XRAY_PROTOCOLS='vless'
for mode in first add replace; do
    INSTALL_MODE=$mode REPLACE_PORT=443 PENDING_INSTANCE_OUTBOUND=__skip__
    if register_protocol vless '{"port":443}'; then exit 1; fi
    [[ -z ${INSTALL_MODE:-} && -z ${REPLACE_PORT:-} ]]
done
if register_protocol mieru '[{"port":443}]'; then exit 1; fi
echo 'PASS registration propagates write failures'
