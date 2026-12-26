#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
CFG=$(mktemp -d)
trap 'rm -rf "$CFG"' EXIT
export TMPDIR=$CFG
DB_FILE=$CFG/db.json
load() { local f; for f in "$@"; do source <(sed -n "/^$f() {/,/^}/p" vless-server.sh); done; }
_err() { echo "$*" >&2; }
_ok() { :; }
_warn() { :; }
RED='' NC=''
case ${1:-all} in
    port)
        load _proto_port_transports _proto_ports_clash check_port_conflict is_internal_port_occupied
        db_list_protocols() { if [[ $1 == xray ]]; then echo "$other"; fi; }
        db_list_ports() { echo 443; }
        db_get_field() { echo 443; }
        other=vless
        check_port_conflict 443 hy2 singbox
        if is_internal_port_occupied 443 hy2; then exit 1; fi
        for other in tuic socks mieru unknown; do
            if check_port_conflict 443 hy2 singbox; then exit 1; fi
        done
        grep -F 'ss "$ss_flags"' vless-server.sh >/dev/null ;;
    digest)
        load _github_sidecar_sha256 _verify_github_release_asset
        _pinned_github_asset_sha256() { return 1; }
        hash=$(printf '%064d' 1)
        _sha256_file() { echo "$hash"; }
        curl() {
            if [[ ${!#} == https://api.github.com/* ]]; then
                [[ $api == yes ]] || return 1
                echo '{"assets":[{"name":"pkg","digest":"sha256:bad"}]}'
                return
            fi
            [[ ${!#} == https://github.com/o/r/releases/download/v1/pkg.dgst ]] || return 1
            while [[ $1 != -o ]]; do shift; done
            echo "SHA256= $side" > "$2"
        }
        verify() { _verify_github_release_asset o/r 1 https://github.com/o/r/releases/download/v1/pkg tmp; }
        api=no side=$hash
        verify
        api=yes
        if verify; then exit 1; fi
        api=no side=invalid
        if verify; then exit 1; else [[ $? == 2 ]]; fi ;;
    watchdog)
        load get_all_services
        echo '{"xray":{"snell":{},"retired":{}},"singbox":{"other":{}}}' > "$DB_FILE"
        [[ $(get_all_services) == 'vless-snell:snell-server ' ]]
        echo '{"xray":{"vless-finalmask":{}},"singbox":{"hy2":{}}}' > "$DB_FILE"
        [[ $(get_all_services) == *vless-reality:xray*vless-singbox:sing-box* ]] ;;
    cron)
        load setup_tg_user_bot_cron
        get_bash_interpreter() { echo "$BASH"; }
        build_cron_command() { echo fake; }
        install_cron_entry() { touch "$CFG/written"; }
        ensure_cron_service_running() { return 1; }
        if setup_tg_user_bot_cron true; then exit 1; fi
        [[ ! -e "$CFG/written" ]]
        ensure_cron_service_running() { :; }
        setup_tg_user_bot_cron true
        [[ -f "$CFG/written" ]] ;;
    sslabel)
        if sed -n '/# SS 传统版加密方式选择/,/Shadowsocks 传统版配置/p' vless-server.sh | grep 'SS2022密码'; then exit 1; fi ;;
    statsbuild)
        # Inspect the candidate check only, never run an update.
        body=$(sed -n '/^_update_core_to_version() {/,/^}/p' vless-server.sh)
        grep -F 'with_v2ray_api' <<< "$body" >/dev/null ;;
    all) for t in sslabel port digest watchdog cron statsbuild; do bash "$0" "$t"; done; exit 0 ;;
esac
echo "PASS $1"
