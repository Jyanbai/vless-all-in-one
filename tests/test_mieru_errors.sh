#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
CFG=$(mktemp -d)
trap 'rm -rf "$CFG"' EXIT
export TMPDIR=$CFG
DB_FILE=$CFG/db.json
echo '{"xray":{"mieru":[{"port":443}]}}' > "$DB_FILE"
for fn in _inject_mieru_chain_bridge _mieru_compile_service_override_plan _mieru_prune_orphan_units create_mieru_services _smart_apply_mieru_instances _mieru_apply_egress_to_candidate _mieru_compile_egress_plan _mieru_needs_multi_egress; do
    source <(sed -n "/^$fn() {/,/^}/p" vless-server.sh | sed "s|/etc/init.d|$CFG|g;s|/etc/systemd/system|$CFG|g")
done
_err() { echo "$*" >&2; }
_warn() { :; }
db_exists() { return 0; }
svc() { touch "$CFG/touched"; }
systemctl() { :; }
_mieru_list_instance_keys() { return 1; }
_mieru_retire_legacy_unit() { touch "$CFG/touched"; }
db_get_chain_node() { return 1; }
db_chain_node_exists() { return 1; }
_mieru_resolve_proxy_endpoint() { return 1; }
_mieru_rule_match_safe() { return 0; }
_infer_global_chain_node() { :; }
db_get_routing_rules() { echo "$ruleset"; }
_mieru_instance_socks_base() { echo 40100; }
db_get_instance_outbound() { return 1; }
case ${1:-all} in
    alpine|debian)
        DISTRO=$1
        touch "$CFG/vless-mieru-443" "$CFG/vless-mieru-443.service"
        if _mieru_prune_orphan_units; then exit 1; fi
        [[ ! -e "$CFG/touched" && -f "$CFG/vless-mieru-443" && -f "$CFG/vless-mieru-443.service" ]]
        if create_mieru_services; then exit 1; fi
        [[ ! -e "$CFG/touched" ]] ;;
    defer)
        _mieru_list_instance_keys() { echo 443; }
        create_mieru_instance_service() { :; }
        _mieru_instance_config_path() { echo "$CFG/live"; }
        _mieru_instance_svc_name() { echo unit; }
        _mieru_prune_orphan_units() { touch "$CFG/pruned"; }
        _smart_apply_core() { return 1; }
        if _smart_apply_mieru_instances; then exit 1; fi
        [[ ! -e "$CFG/pruned" ]]
        _smart_apply_core() { :; }
        _smart_apply_mieru_instances
        [[ -e "$CFG/pruned" && -e "$CFG/touched" ]] ;;
    smart)
        create_mieru_services() { return 1; }
        if _smart_apply_mieru_instances; then exit 1; fi ;;
    legacy)
        echo '{}' > "$CFG/candidate"
        if _mieru_apply_egress_to_candidate "$CFG/candidate" '{"mode":"legacy","legacy_name":"lost"}'; then exit 1; fi ;;
    single|multi|read)
        ruleset='[{"type":"all","outbound":"chain:lost"}]'
        if [[ $1 == multi ]]; then ruleset='[{"type":"all","outbound":"chain:lost"},{"type":"all","outbound":"direct"}]'; fi
        key=''
        if [[ $1 == read ]]; then key=443; ruleset='[]'; fi
        if _mieru_compile_egress_plan "$key"; then exit 1; fi ;;
    warp|balancer)
        warp_status() { echo disabled; }
        db_balancer_group_exists() { return 1; }
        ruleset=$(jq -nc --arg t "$1" '[{type:"all",outbound:(if $t=="warp" then $t else "balancer:lost" end)}]')
        if _mieru_compile_egress_plan; then exit 1; fi ;;
    lost|fallback|order|isolate)
        echo '{"inbounds":[],"routing":{"rules":[{"inboundTag":["api"]},{"network":"tcp","outboundTag":"direct"}]}}' > "$CFG/config.json"
        _mieru_chain_needs_xray_bridge() { return 0; }
        _mieru_list_instance_keys() { printf '%s\n' 1 2; }
        target=block
        if [[ $1 == lost ]]; then
            target=chain:lost
            gen_xray_chain_outbound() { return 1; }
        fi
        if [[ $1 == fallback ]]; then target=warp; fi
        _mieru_compile_egress_plan() {
            jq -nc --arg id "$1" --arg t "$target" '{mode:"multi",bridges:[{inbound:("fb"+$id),port:(40100+($id|tonumber)),fallback:true}],fallback_rules:[{type:"all",outbound:(if $id=="1" then $t else "direct" end)}]}'
        }
        if [[ $1 == fallback || $1 == lost ]]; then
            if _inject_mieru_chain_bridge; then exit 1; fi
        else
            _inject_mieru_chain_bridge
            if [[ $1 == order ]]; then
                jq -e '.routing.rules[0].inboundTag==["api"] and .routing.rules[-1].outboundTag=="direct"' "$CFG/config.json"
            else
                jq -e '[.routing.rules[]|select(.inboundTag==["fb2"])][0].outboundTag=="direct"' "$CFG/config.json"
            fi
        fi ;;
    all) for item in defer warp balancer lost fallback order isolate alpine debian smart legacy single multi read; do bash "$0" "$item"; done; exit 0 ;;
esac
echo "PASS $1"
