#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
CFG=$(mktemp -d)
trap 'rm -rf "$CFG"' EXIT
export TMPDIR=$CFG
DB_FILE=$CFG/db.json DB_LOCK_FILE=$CFG/lock
G= C= NC= R= D=
_err() { echo "$*" >&2; }
check_cmd() { return 1; }
load() { local f; for f; do source <(sed -n "/^$f() {/,/^}/p" vless-server.sh); done; }
case ${1:-all} in
    users)
        load _db_lock_acquire _db_lock_release _ensure_singbox_default_users
        mkdir "$CFG/bin"
        for c in jq mkdir dirname flock date mktemp mv rm chmod cmp; do ln -s "$(command -v "$c")" "$CFG/bin/$c"; done
        echo '{"singbox":{"hy2":[{"password":"p","users":[{"name":"u"},{"name":"default","enabled":false,"used":3,"expire_date":"2030-01-01"}]}, {"username":"y"}],"tuic":{"password":"x","uuid":"id"},"anytls":{"uuid":"a"}}}' > "$DB_FILE"
        PATH="$CFG/bin" _ensure_singbox_default_users
        jq -e --arg d "$(date +%F)" '.singbox | (.hy2[0].users[1]=={name:"default",enabled:false,used:3,expire_date:"2030-01-01",created:$d,quota:0,uuid:"p"}) and .hy2[1].users[0].uuid=="y" and .tuic.users[0].uuid=="id" and .anytls.users[0].uuid=="a"' "$DB_FILE" ;;
    rules)
        load _run_python3 _singbox_ruleset_path _singbox_ruleset_source_path _build_singbox_geosite_ruleset _build_singbox_geoip_ruleset
        python3() { return 7; }
        sing-box() { touch "$CFG/compiled"; }
        for kind in geoip geosite; do
            if "_build_singbox_${kind}_ruleset" "$kind-cn" 2>"$CFG/error"; then exit 1; fi
            grep python3 "$CFG/error"
            [[ ! -e "$CFG/compiled" ]]
        done ;;
    check)
        load _singbox_check _smart_validate_config
        check_cmd() { :; }
        sing-box() { [[ ${ENABLE_DEPRECATED_LEGACY_DOMAIN_STRATEGY_OPTIONS:-} == true && "$*" == "check -c $DB_FILE" ]]; }
        unset ENABLE_DEPRECATED_LEGACY_DOMAIN_STRATEGY_OPTIONS
        echo '{}' > "$DB_FILE"
        _smart_validate_config singbox "$DB_FILE" ;;
    apt)
        umask 077
        # Only run the repository fragment with temporary paths and mock package calls.
        source <(sed -n '/^install_warp_official() {/,/^}/p' vless-server.sh | sed -n '/local warp_key_tmp/,/^    elif /{ /^    elif /!p; }' | sed "1i repo() {" | sed "s|/usr/share/keyrings|$CFG|g;s|/etc/apt/sources.list.d|$CFG|g;\$a }")
        check_cmd() { :; }
        lsb_release() { echo unknown; }
        curl() { :; }
        gpg() { : > "$CFG/cloudflare-warp-archive-keyring.gpg"; }
        _warn() { :; }
        apt-get() { [[ $1 == update ]]; }
        for DISTRO in debian ubuntu; do
            if repo; then exit 1; fi
            for f in "$CFG"/*.gpg "$CFG"/*.list; do [[ $(stat -c %a "$f") == 644 ]]; done
            case $DISTRO in
                debian) grep -E ' (bookworm|trixie) main' "$CFG"/*.list ;;
                ubuntu) grep -E ' (jammy|noble) main' "$CFG"/*.list ;;
            esac
        done ;;
    registration)
        load warp_status
        source <(sed -n '/^    register_warp_account() {/,/^    }/p' vless-server.sh)
        sleep() { :; }
        check_cmd() { :; }
        db_get_warp_mode() { echo official; }
        warp-cli() { echo 'Status: Disconnected (Registration Missing)'; }
        if register_warp_account; then exit 1; fi
        [[ $(warp_status) == not_configured ]]
        warp-cli() { echo 'Status: Disconnected'; }
        [[ $(warp_status) == registered ]]
        register_warp_account ;;
    anytls)
        declare -A PROTO_SVC PROTO_KIND PROTO_BIN
        source <(sed -n '/^PROTO_SVC\[anytls\]/p' vless-server.sh)
        [[ ${PROTO_SVC[anytls]} == vless-singbox && ${PROTO_KIND[anytls]} == singbox ]]
        source <(sed -n '/^create_service() {/,/^    _write_openrc()/{ /^    _write_openrc()/!p; }' vless-server.sh | sed '$a return 1; }')
        declare -A PROTO_EXEC=()
        create_singbox_service() { touch "$CFG/shared"; }
        create_service anytls
        [[ -f "$CFG/shared" ]]
        load get_all_services
        echo '{"xray":{"anytls":{}},"singbox":{"anytls":{}}}' > "$DB_FILE"
        [[ $(get_all_services) == 'vless-singbox:sing-box ' ]] ;;
    mieru|naive)
        load _map_arch
        # Stop before dependency installation even on the unfixed script.
        source <(sed -n "/^install_$1() {/,/_err .*架构/p" vless-server.sh | sed '$a return 0; }')
        _ensure_mita_runtime() { :; }
        uname() { echo "$machine"; }
        machine=armv7l
        if "install_$1"; then exit 1; fi
        machine=aarch64
        if [[ $1 == naive ]]; then
            if install_naive; then exit 1; fi
        else install_mieru; fi ;;
    days)
        load _expire_after_days _set_user_expire_date
        W=
        get_protocol_name() { echo test; }
        db_list_users() { echo a; }
        db_get_user_expire_date() { :; }
        db_get_user_field() { echo true; }
        db_set_user_expire_date() { echo "$4" > "$CFG/result"; }
        _line() { :; }
        _item() { :; }
        _ok() { :; }
        for engine in gnu busybox; do
            if [[ $engine == busybox ]] && ! command -v busybox >/dev/null; then continue; fi
            date() {
                if [[ $1 == +%Y-%m-%d ]]; then echo "$mock_today"
                elif [[ $1 == -v* || ${2:-} == +*days ]]; then return 1
                elif [[ $engine == busybox ]]; then busybox date "$@"
                else command date "$@"; fi
            }
            export TZ=America/New_York
            for pair in 2024-02-28/2024-02-29 2025-12-31/2026-01-01 2026-03-08/2026-03-09 2026-11-01/2026-11-02; do
                mock_today=${pair%/*}
                _set_user_expire_date xray vless <<< $'1\n1' >/dev/null
                [[ $(cat "$CFG/result") == "${pair#*/}" ]]
            done
            for n in 0 -1 36501 99999999999999999999 x; do
                if _expire_after_days "$n"; then exit 1; fi
            done
        done ;;
    all) for t in users rules check apt registration anytls mieru naive days; do bash "$0" "$t"; done ;;
    *) exit 2 ;;
esac
