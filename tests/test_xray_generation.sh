#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
CFG=$(mktemp -d)
trap 'rm -rf "$CFG"' EXIT
export TMPDIR=$CFG
for fn in _xray_check_route_targets gen_xray_routing_rules gen_xray_chain_outbound generate_xray_config add_xray_inbound_v2 _instance_inbound_tag gen_xray_ip_routing_rules; do
    source <(sed -n "/^$fn() {/,/^}/p" vless-server.sh | sed "s|/var/log/xray|$CFG/log|g")
done
_err() { echo "$*" >&2; }
_ok() { :; }
_warn() { :; }
get_xray_protocols() { echo vless-ws-notls; }
_listen_addr() { echo 127.0.0.1; }
db_get_routing_rules() { echo '[]'; }
gen_xray_user_routing_rules() { echo '[]'; }
gen_xray_instance_outbound_rules() { echo '[]'; }
db_get() { echo '[{"port":443,"uuid":"a"},{"port":444,"uuid":"b"}]'; }
db_exists() { return 1; }
_is_valid_port() { return 0; }
gen_xray_vless_clients() { echo '[]'; }
_inject_mieru_chain_bridge() { return 0; }

db_get_warp_mode() { echo disabled; }
db_get_balancer_groups() { echo '[]'; }
db_get_chain_node() { return 1; }
gen_xray_warp_outbound() { return 1; }
db_get_ip_routing_rules() { echo '[]'; }
db_ip_routing_enabled() { return 1; }
gen_xray_ip_routing_outbounds() { echo '[]'; }
case ${1:-all} in
    chain|warp|balancer|emptygroup|member|valid)
        target=$1
        case $1 in
            chain) target=chain:missing ;;
            balancer) target=balancer:missing ;;
            emptygroup|member|valid)
                target=balancer:pool
                nodes='["a"]'
                if [[ $1 == emptygroup ]]; then nodes='[]'; fi
                db_get_balancer_groups() { jq -nc --argjson nodes "$nodes" '[{name:"pool",strategy:"random",nodes:$nodes}]'; }
                if [[ $1 == valid ]]; then
                    db_get_chain_node() { echo '{"server":"example.org","port":1080,"type":"socks"}'; }
                fi ;;
        esac
        db_get_routing_rules() { jq -nc --arg t "$target" '[{type:"all",outbound:$t}]'; }
        if [[ $1 == valid ]]; then
            generate_xray_config
            jq -e '.routing.rules[-1].balancerTag=="balancer-pool"' "$CFG/config.json" >/dev/null
        elif generate_xray_config; then exit 1; fi ;;
    reject)
        db_get_routing_rules() { echo '[{"type":"all","outbound":"reject"}]'; }
        gen_xray_routing_rules | jq -e '.[0].outboundTag=="block"' ;;
    read|compile)
        if [[ $1 == read ]]; then
            db_get_routing_rules() { return 1; }
        else
            db_get_routing_rules() { echo '[{"type":"all","outbound":"block"}]'; }
            gen_xray_routing_rules() { return 1; }
        fi
        if generate_xray_config; then exit 1; fi ;;
    via)
        if gen_xray_chain_outbound '{"type":"socks","server":"example.org","port":1080,"via_warp":true}'; then exit 1; fi ;;

    ports|override)
        source <(sed -n '/^gen_xray_instance_outbound_rules() {/,/^}/p' vless-server.sh)
        db_list_ports() { echo 443; }
        if [[ $1 == ports ]]; then db_list_ports() { return 1; }; fi
        db_get_instance_outbound() { return 1; }
        if gen_xray_instance_outbound_rules; then exit 1; fi ;;
    bridge)
        _inject_mieru_chain_bridge() { return 1; }
        if generate_xray_config; then exit 1; fi ;;

    users|globalusers)
        source <(sed -n '/^gen_xray_user_routing_rules() {/,/^}/p' vless-server.sh)
        db_get_users_stats() { return 1; }
        if [[ $1 == globalusers ]]; then
            db_get_routing_rules() { echo '[{"type":"all","outbound":"block"}]'; }
        fi
        if generate_xray_config; then exit 1; fi ;;
    write)
        db_get_routing_rules() { echo '[{"type":"all","outbound":"block"}]'; }
        mv() {
            if jq -e '.routing.rules|length==2' "$1" >/dev/null; then return 1; fi
            command mv "$@"
        }
        if generate_xray_config; then exit 1; fi ;;
    stale|strict|clone|route)
        db_ip_routing_enabled() { return 0; }
        db_get_ip_routing_rules() { echo '[{"inbound_ip":"127.0.0.2","outbound_ip":"127.0.0.3"}]'; }
        gen_xray_ip_routing_outbounds() { echo '[{"tag":"direct-ip-127-0-0-3","protocol":"freedom"}]'; }
        ;;&
    stale)
        echo '{"inbounds":[{"tag":"ip-in-127-0-0-2-999"}]}' > "$CFG/config.json"
        db_get_routing_rules() { echo '[{"type":"all","outbound":"block"}]'; }
        generate_xray_config
        jq -e '(.routing.rules|length)==3 and .routing.rules[2].outboundTag=="block"' "$CFG/config.json" ;;
    strict)
        generate_xray_config
        jq -e '(.inbounds|length)==5 and .routing.rules[1].inboundTag==["ip-in-127-0-0-2-443","ip-in-127-0-0-2-444"]' "$CFG/config.json" >/dev/null ;;
    clone|route)
        fault=$1
        mv() {
            if [[ $fault == clone ]] && jq -e '.inbounds|length==5' "$1" >/dev/null; then return 1; fi
            if [[ $fault == route ]] && jq -e '.routing.rules|length==2' "$1" >/dev/null; then return 1; fi
            command mv "$@"
        }
        if generate_xray_config; then exit 1; fi ;;
    all) for key in users globalusers write stale strict clone route ports override bridge chain warp balancer emptygroup member valid via reject read compile; do bash "$0" "$key"; done; exit 0 ;;
esac
echo "PASS $1"
