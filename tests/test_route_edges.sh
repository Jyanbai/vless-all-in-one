#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
CFG=$(mktemp -d)
trap 'rm -rf "$CFG"' EXIT
export TMPDIR=$CFG
DB_FILE=$CFG/db.json
echo '{"xray":{"mieru":[{"port":443}]}}' > "$DB_FILE"
for fn in _mieru_prune_orphan_units _mieru_instance_slug _mieru_resolve_proxy_endpoint _mieru_proxy_slug _mieru_egress_classify _mieru_compile_egress_plan _mieru_needs_multi_egress _mieru_compile_service_override_plan _mieru_rule_match_safe _mieru_chain_needs_xray_bridge _mieru_apply_egress_to_candidate _mieru_instance_index _mieru_instance_socks_base; do
    source <(sed -n "/^$fn() {/,/^}/p" vless-server.sh | sed "s|/etc/init.d|$CFG/init|g;s|/etc/systemd/system|$CFG/system|g")
done
_err() { echo "$*" >&2; }
db_exists() { :; }
db_chain_node_exists() { return 0; }
db_get_routing_rules() { echo '[]'; }
db_get_chain_node() { :; }
db_get_instance_outbound() { :; }
_mieru_list_instance_keys() { echo 443; }
db_list_ports() { _mieru_list_instance_keys; }
_infer_global_chain_node() { :; }
_mieru_chain_node_name() { return 1; }
warp_status() { echo configured; }
systemctl() { :; }
svc() { touch "$CFG/stop"; }
case ${1:-all} in
    absent)
        for DISTRO in alpine debian; do _mieru_prune_orphan_units; done ;;
    empty)
        DISTRO=alpine
        mkdir "$CFG/init"
        touch "$CFG/init/vless-mieru-443"
        _mieru_list_instance_keys() { :; }
        if _mieru_prune_orphan_units; then exit 1; fi
        [[ -f "$CFG/init/vless-mieru-443" ]] ;;
    group|member)
        db_balancer_group_exists() { :; }
        db_get_balancer_group() { echo '{"nodes":[]}'; }
        if [[ $1 == member ]]; then
            db_get_balancer_group() { echo '{"nodes":["lost"]}'; }
            db_chain_node_exists() { return 1; }
        fi
        if _mieru_compile_service_override_plan balancer:g >/dev/null; then exit 1; fi
        db_chain_node_exists() { :; }
        db_get_balancer_group() { echo '{"nodes":["good"]}'; }
        _mieru_compile_service_override_plan balancer:g | jq -e '.bridges|length==1' ;;
    inherited|legacy)
        db_get_chain_node() { echo '{"type":"socks","via_warp":true,"server":"example.org","port":1080}'; }
        db_get_warp_mode() { echo wgcf; }
        _mieru_chain_node_name() { echo n; }
        check_cmd() { :; }
        if [[ $1 == inherited ]]; then
            _mieru_chain_needs_xray_bridge
        else
            echo '{}' > "$CFG/candidate"
            _mieru_apply_egress_to_candidate "$CFG/candidate" '{"mode":"legacy","legacy_name":"n"}'
            jq -e '.egress.proxies[0].host=="127.0.0.1"' "$CFG/candidate"
        fi ;;
    via)
        db_get_chain_node() { echo '{"type":"socks","via_warp":true,"server":"example.org","port":1080}'; }
        db_get_warp_mode() { echo disabled; }
        if _mieru_resolve_proxy_endpoint n 0; then exit 1; fi
        db_get_warp_mode() { echo wgcf; }
        [[ $(_mieru_resolve_proxy_endpoint n 0 | tail -1) == 1 ]] ;;
    endpoint)
        if _mieru_resolve_proxy_endpoint missing 0; then exit 1; fi ;;
    conditional)
        db_get_routing_rules() { echo '[{"type":"custom","domains":"example.org","outbound":"warp"}]'; }
        _mieru_compile_egress_plan 443 | jq -e '.fallback_rules[0].domains=="example.org"' ;;
    block)
        db_get_routing_rules() { echo '[{"type":"all","outbound":"block"}]'; }
        _mieru_compile_egress_plan 443 | jq -e '.rules[0].action=="REJECT"' ;;
    index)
        if _mieru_instance_socks_base 999; then exit 1; fi ;;
    mixed)
        _infer_global_chain_node() { echo example; }
        db_get_chain_node() { echo '{"type":"vless","server":"example.org","port":443}'; }
        _mieru_list_instance_keys() { printf '%s\n' 443 444; }
        _mieru_compile_egress_plan 444 | jq -e '.bridges[0].port==40132 and .proxies[0].port==40132' ;;
    all) for k in group member inherited legacy via absent empty endpoint conditional block index mixed; do bash "$0" "$k"; done; exit 0 ;;
esac
echo "PASS $1"
