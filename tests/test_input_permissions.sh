#!/usr/bin/env bash
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
CFG=$(mktemp -d)
trap 'rm -rf "$CFG"' EXIT
export TMPDIR=$CFG
for fn in _is_valid_port _mieru_valid_port _is_valid_ipv4_literal _is_valid_ipv6_literal _is_valid_domain_or_ip _is_valid_dns_server_list _save_join_info; do
    source <(sed -n "/^$fn() {/,/^}/p" vless-server.sh)
done
get_connection_addresses() { echo '127.0.0.1|'; }
gen_test_link() { echo 'test'; }
_err() { echo "$*" >&2; }
case ${1:-all} in
    port)
        if _is_valid_port 18446744073709551617; then exit 1; fi
        _is_valid_port 65535 ;;
    mieru)
        if _mieru_valid_port 18446744073709553616; then exit 1; fi
        _mieru_valid_port 1025 ;;
    ipv4)
        if _is_valid_ipv4_literal 18446744073709551616.1.1.1; then exit 1; fi
        if _is_valid_domain_or_ip 18446744073709551616.1.1.1; then exit 1; fi
        _is_valid_ipv4_literal 255.1.2.3 ;;
    ipv6)
        if _is_valid_domain_or_ip 1:2; then exit 1; fi
        if _is_valid_ipv6_literal '::1:'; then exit 1; fi
        _is_valid_domain_or_ip '2001:db8::1'
        _is_valid_ipv6_literal '::' ;;
    dns)
        if _is_valid_dns_server_list $'1.1.1.1\ninvalid'; then exit 1; fi
        _is_valid_dns_server_list '1.1.1.1,::1' ;;
    mode|link|failure)
        echo old > "$CFG/old"
        cp "$CFG/old" "$CFG/test.join"
        chmod 644 "$CFG/test.join"
        case $1 in
            link) ln -sf "$CFG/old" "$CFG/test.join" ;;
            failure) gen_test_link() { return 1; } ;;
        esac
        if [[ $1 == failure ]]; then
            if _save_join_info test test gen_test_link; then exit 1; fi
            cmp "$CFG/test.join" "$CFG/old"
        else
            _save_join_info test test gen_test_link
            [[ ! -L "$CFG/test.join" && $(cat "$CFG/old") == old && $(stat -c %a "$CFG/test.join") == 600 ]]
        fi ;;
    all) for k in port mieru ipv4 ipv6 dns mode link failure; do bash "$0" "$k"; done; exit 0 ;;
esac
echo "PASS $1"
