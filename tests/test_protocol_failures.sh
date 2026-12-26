#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
CFG=$(mktemp -d)
trap 'rm -rf "$CFG"' EXIT
DB_FILE=$CFG/db.json
export TMPDIR=$CFG
for fn in _ss_legacy_active_users _ss_legacy_xray_settings _ss_legacy_singbox_inbound _singbox_stat_key_for_user gen_singbox_routing_rules gen_singbox_chain_outbound gen_server_config gen_snell_server_config gen_snell_v5_server_config gen_snell_v6_server_config gen_naive_server_config generate_singbox_config db_get db_list_protocols _is_valid_port; do
    end="^}"
    if [[ $fn == gen_naive_server_config ]]; then end="^# mieru "; fi
    source <(sed -n "/^$fn() {/,/$end/p" vless-server.sh | sed "s|/var/log/caddy|$CFG/log|g;s|/var/www/html|$CFG/web|g")
done
_err() { echo "$*" >&2; }
_ok() { :; }
_listen_addr() { echo 127.0.0.1; }
_has_ipv6() { return 1; }
_fmt_hostport() { echo "$1:$2"; }
_is_valid_dns_server_list() { :; }
_save_join_info() { touch "$CFG/published"; }
build_config() { echo '{}'; }
register_protocol() { return 1; }
_ensure_singbox_default_users() { :; }
_get_singbox_stat_user_mappings() { :; }
sing-box() { return 1; }
db_get_routing_rules() { echo '[]'; }
echo '{"singbox":{"hy2":{"password":"a","port":443}}}' > "$DB_FILE"
echo '{"old":true}' > "$CFG/singbox.json"

db_get_warp_mode() { echo disabled; }
db_get_balancer_groups() { echo '[]'; }
db_get_chain_node() { return 1; }
gen_singbox_warp_outbound() { return 1; }
_ensure_singbox_rulesets_from_routing_rules() { :; }
_build_singbox_ruleset_defs() { echo '[]'; }
db_get_ip_routing_rules() { echo '[]'; }
db_ip_routing_enabled() { return 1; }
gen_xray_ip_routing_outbounds() { echo '[]'; }
case ${1:-all} in
    userwarp)
        echo '{"singbox":{"hy2":{"port":443,"password":"x","users":[{"name":"a","routing":"warp","uuid":"z"}]}}}' > "$DB_FILE"
        if generate_singbox_config; then exit 1; fi
        jq -e '.old' "$CFG/singbox.json"
        db_get_warp_mode() { echo official; }
        gen_singbox_warp_outbound() { echo '{"type":"socks","tag":"warp"}'; }
        generate_singbox_config
        jq -e '.route.rules[0].outbound=="warp" and any(.outbounds[]; .tag=="warp")' "$CFG/singbox.json"
        db_get_warp_mode() { echo wgcf; }
        gen_singbox_warp_outbound() { echo '{"endpoint":{"type":"wireguard","tag":"warp"}}'; }
        generate_singbox_config
        jq -e '.endpoints[0].tag=="warp"' "$CFG/singbox.json" ;;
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
            generate_singbox_config
            jq -e '.route.rules[-1].outbound=="balancer-pool"' "$CFG/singbox.json" >/dev/null
        elif generate_singbox_config; then exit 1; fi ;;
    reject)
        db_get_routing_rules() { echo '[{"type":"all","outbound":"reject"}]'; }
        gen_singbox_routing_rules | jq -e '.[0].outbound=="block"' ;;
    read|compile)
        if [[ $1 == read ]]; then
            db_get_routing_rules() { return 1; }
        else
            db_get_routing_rules() { echo '[{"type":"all","outbound":"block"}]'; }
            gen_singbox_routing_rules() { return 1; }
        fi
        if generate_singbox_config; then exit 1; fi ;;
    via)
        if gen_singbox_chain_outbound '{"type":"socks","server":"example.org","port":1080,"via_warp":true}'; then exit 1; fi ;;

    usergroup)
        echo '{"singbox":{"hy2":{"port":443,"password":"x","users":[{"name":"a","routing":"balancer:lost","uuid":"z"}]}}}' > "$DB_FILE"
        if generate_singbox_config; then exit 1; fi ;;
    user)
        echo '{"singbox":{"hy2":{"port":443,"password":"x","users":[{"name":"a","routing":"chain:lost","uuid":"z"}]}}}' > "$DB_FILE"
        if generate_singbox_config; then exit 1; fi ;;

    registration)
        failed=0
        for fn in gen_server_config gen_snell_server_config gen_snell_v5_server_config gen_snell_v6_server_config gen_naive_server_config; do
            case $fn in
                gen_server_config) set -- a 443 b c d e ;;
                gen_naive*) set -- a b 443 example.org ;;
                *) set -- a 443 ;;
            esac
            if "$fn" "$@"; then echo "FAIL $fn"; failed=1; fi
        done
        [[ $failed == 0 && ! -e "$CFG/published" && ! -e "$CFG/role" ]] ;;
    ss)
        cfg='{"port":443,"method":"aes-256-gcm","password":"old","users":[{"name":"a","uuid":"new"},{"name":"off","uuid":"no","enabled":false},{"name":"over","uuid":"bad","used":10,"quota":10}]}'
        jq -nc --argjson cfg "$cfg" '{singbox:{"ss-legacy":$cfg}}' > "$DB_FILE"
        generate_singbox_config
        jq -e '[.inbounds[0].users[].password]==["new"]' "$CFG/singbox.json" ;;
    quota)
        echo '{"singbox":{"hy2":{"password":"old","port":443,"users":[{"name":"default","uuid":"old","quota":10,"used":10},{"name":"late","uuid":"expired","expire_date":"2001-01-01"}]}}}' > "$DB_FILE"
        openssl() { printf '%032d' 1; }
        generate_singbox_config
        jq -e '.inbounds[0].users | length==1 and .[0].name=="quota-disabled" and .[0].password!="old"' "$CFG/singbox.json" ;;
    disabled)
        echo '{"singbox":{"hy2":{"password":"a","port":443,"users":[{"name":"default","uuid":"a","enabled":false},{"name":"active","uuid":"b"},{"name":"off","uuid":"c","enabled":false}]}}}' > "$DB_FILE"
        generate_singbox_config
        jq -e '[.inbounds[].users[].password]==["b"]' "$CFG/singbox.json" ;;
    multi)
        echo '{"singbox":{"hy2":[{"password":"a","port":443,"users":[{"name":"extra","uuid":"z"}]},{"password":"b","port":444}]}}' > "$DB_FILE"
        generate_singbox_config
        jq -e '([.inbounds[].tag]|unique|length)==2 and [.inbounds[].listen_port]==[443,444] and [.inbounds[].users[].password]==["a","z","b"]' "$CFG/singbox.json" ;;
    cert|write|normalize)
        case $1 in
            cert) echo '{"singbox":{"hy2":{"password":"a","port":443},"anytls":{"port":444,"password":"b"}}}' > "$DB_FILE" ;;
            write) jq() { [[ "$*" != *'.inbounds = $ibs'* ]] || return 1; command jq "$@"; } ;;
            normalize) _ensure_singbox_default_users() { return 1; } ;;
        esac
        if generate_singbox_config; then exit 1; fi
        jq -e '.old' "$CFG/singbox.json" ;;
    all) for item in quota ss registration disabled multi cert write normalize user userwarp usergroup chain warp balancer emptygroup member valid via reject read compile; do bash "$0" "$item"; done; exit 0 ;;
esac
echo PASS
