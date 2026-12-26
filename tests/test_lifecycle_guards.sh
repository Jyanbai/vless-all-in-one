#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
CFG=$(mktemp -d)
trap 'rm -rf "$CFG"' EXIT
export TMPDIR=$CFG
_err() { echo "$*" >&2; }
_info() { :; }
for fn in unregister_protocol cleanup_hy2_nat_rules _verify_script_blob _fetch_script_tmp; do
    source <(sed -n "/^$fn() {/,/^}/p" vless-server.sh)
done
case ${1:-all} in
    delete)
        db_del() { [[ $1 != xray ]]; }
        _db_apply() { return 1; }
        if unregister_protocol vless; then exit 1; fi ;;
    inventory)
        if grep -E 'local remaining_(xray|singbox)=\$\(get_' vless-server.sh; then exit 1; fi ;;
    partial)
        if sed -n '/^uninstall_specific_protocol() {/,/^}/p' vless-server.sh | grep -E '^[ ]+_regenerate_proxy_configs mieru$'; then exit 1; fi
        # Static guard only. Never invoke the uninstall workflow.
        body=$(sed -n '/^uninstall_specific_protocol() {/,/^}/p' vless-server.sh)
        if grep -E '^[ ]+(unregister_protocol|db_remove_port) .+"$' <<< "$body"; then exit 1; fi
        grep -F 'cleanup_hy2_nat_rules "$selected_protocol"' <<< "$body"
        if grep -E 'if generate_(xray|singbox)_config; then' <<< "$body"; then exit 1; fi ;;
    remaining)
        # Extract only the read after a Mieru deletion, never the removal workflow.
        source <(
            echo 'read_remaining() {'
            sed -n '/^            local remaining_ports$/,/^            if \[\[ -z "\$remaining_ports"/{ /if \[\[ -z "\$remaining_ports"/!p; }' vless-server.sh
            echo 'return 0'
            echo '}'
        )
        selected_protocol=mieru DB_FILE=$CFG/db.json
        db_list_ports() { return 1; }
        _limited_change_rollback() { touch "$CFG/rollback"; }
        echo '{"xray":{"mieru":[{"port":444}]}}' > "$DB_FILE"
        if read_remaining; then exit 1; fi
        [[ -f "$CFG/rollback" ]]
        echo '{}' > "$DB_FILE"
        read_remaining ;;
    nat)
        db_exists() { :; }
        db_get_field() { if [[ $3 == port && $2 == hy2 ]]; then echo 443; elif [[ $3 == port ]]; then echo 444; fi; }
        iptables() { echo "$*" >> "$CFG/commands"; }
        ip6tables() { iptables "$@"; }
        cleanup_hy2_nat_rules hy2
        grep -F 'vless-hy2-hop' "$CFG/commands" >/dev/null
        if grep -F '444' "$CFG/commands"; then exit 1; fi ;;
    backup|sync)
        # Only the local file-copy statements are exercised with temporary paths.
        script_path=$CFG/current system_script=$CFG/system tmp_file=$CFG/source
        echo old > "$script_path"; echo system > "$system_script"; echo new > "$tmp_file"
        fault=$1
        if [[ $fault == sync ]]; then command cp "$script_path" "$script_path.bak"; echo new > "$script_path"; fi
        cp() { if [[ $fault == backup || $1 != -p ]]; then return 1; fi; command cp "$@"; }
        install() { return 1; }
        source <(
            echo "copy_fragment() {"
            if [[ $fault == backup ]]; then
                sed -n '/^    # 备份当前脚本$/,/^    # 替换当前运行的脚本/p' vless-server.sh
            else
                sed -n '/^        # 如果当前脚本不是系统目录的脚本/,/^        fi$/p' vless-server.sh
            fi
            echo "return 0"
            echo "}"
        )
        if copy_fragment; then exit 1; fi
        [[ $(cat "$script_path") == old && $(cat "$system_script") == system ]] ;;
    fetch)
        SCRIPT_RAW_URL=https://example.invalid/test SCRIPT_SOURCE_REPO=test SCRIPT_SOURCE_REF=main SCRIPT_SOURCE_PATH=test
        curl() {
            while [[ $1 != -o ]]; do shift; done
            [[ $3 == "$SCRIPT_RAW_URL"?t=* ]] || return 1
            echo "$payload" > "$2"
        }
        _verify_github_blob() { [[ $accepted == yes ]]; }
        payload='readonly VERSION="0"' accepted=no
        if _fetch_script_tmp; then exit 1; fi
        accepted=yes payload='if ('
        if _fetch_script_tmp; then exit 1; fi
        [[ -z $(ls -A "$CFG") ]] ;;
    all) for t in delete inventory partial remaining nat backup sync fetch; do bash "$0" "$t"; done; exit 0 ;;
esac
echo "PASS $1"
