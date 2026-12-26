#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")/.."
root=$(mktemp -d)
trap 'if [[ -n ${pid:-} ]]; then kill "$pid" 2>/dev/null || true; fi; rm -rf "$root"' EXIT
CFG=$root
mkdir "$root/bin"
# Load only the functions under test, with all binary writes redirected.
load_function() {
    sed -n "/^$1() {/,/^}/p" vless-server.sh | sed "s|/usr/local/bin|$root/bin|g"
}
for name in _backup_core_binary _rollback_core_binary _update_core_to_version _install_xray_for_finalmask; do
    source <(load_function "$name")
    declare -F "$name" >/dev/null
done
_err() { echo "$*" >&2; }
_warn() { :; }
_info() { :; }
_ok() { :; }
_get_core_backup_dir() { echo "$root"; }
xray() { echo "Xray 1.2.3"; }
sing-box() { echo "sing-box version 1.14.0"; }
# Multi-call coreutils cannot run under another name, so use a copy of bash.
cp "$BASH" "$root/bin/xray"
mkfifo "$root/hold"
"$root/bin/xray" -c 'exec 3<>"$1"; read -r -u 3' _ "$root/hold" &
pid=$!
sleep 0.05
cp /bin/true "$root/old"
_rollback_core_binary xray "$root/old"
cmp "$root/bin/xray" "$root/old"
test -x "$root/bin/xray"
kill -0 "$pid"
echo "PASS rollback while executable is running"
source <(load_function _xray_validate_existing_configs)
mock_xray() { [[ "$(cat "${!#}")" == valid ]]; }
_xray_validate_existing_configs mock_xray
echo valid > "$CFG/config.json"
echo invalid > "$CFG/ss2022-shadowtls-backend.json"
if _xray_validate_existing_configs mock_xray; then exit 1; fi
echo valid > "$CFG/ss2022-shadowtls-backend.json"
_xray_validate_existing_configs mock_xray
echo "PASS Xray backend validation"
for name in _xray_stop_for_update _core_unit_running _restore_core_services update_xray_core update_snell_v6_core _is_snell_v6_version update_mieru_core update_singbox_core; do
    source <(load_function "$name")
done
_check_core_update_deps() { :; }
_confirm_core_update() { :; }
_confirm_core_update_version() { :; }
db_exists() { return 1; }
sleep() { :; }
_get_core_version() { echo 1.2.3; }
_show_changelog_summary() { :; }
_mieru_list_instance_keys() { printf '%s\n' a b c; }
_mieru_instance_svc_name() { echo "instance-$1"; }
_mieru_any_live_config_invalid() { return 1; }
_get_snell_v6_version() { echo 6.0.0rc; }
SNELL_V6_INSTALLED_VERSION_FILE=$root/tag
_save_snell_v6_installed_version() { echo "$1" > "$root/tag"; }
declare -A active=()
stop_fail='' start_fail='' installed_core=''
svc() {
    case $1 in
        status) [[ ${active[$2]:-} == yes ]] ;;
        stop) stop_count=$((stop_count+1)); [[ "$2" != "$stop_fail" ]] || return 1; active[$2]=no ;;
        start)
            if [[ $2 == "$start_fail" ]]; then start_fail=''; return 1; fi
            active[$2]=yes ;;
        *) return 1 ;;
    esac
}
stop_count=0
install_xray() {
    [[ ${active[vless-reality]} == yes ]] || exit 5
    [[ "$reject_candidate" == no ]] || return 1
    _xray_stop_for_update || return 1
    installed_core=xray
    cp /bin/false "$root/bin/xray"
}
active[vless-reality]=yes
active[vless-ss2022-shadowtls-backend]=yes
ln "$root/bin/xray" "$root/original-inode"
reject_candidate=yes
if update_xray_core; then exit 1; fi
[[ "$stop_count" == 0 && ${active[vless-reality]} == yes ]]
[[ "$root/bin/xray" -ef "$root/original-inode" ]] || { echo "FAIL preflight replaced live binary"; exit 1; }
echo "PASS failed preflight leaves Xray running"
reject_candidate=no
stop_fail=vless-ss2022-shadowtls-backend
if update_xray_core; then exit 1; fi
[[ -z "$installed_core" && ${active[vless-reality]} == yes ]]
stop_fail=''
if update_xray_core; then exit 1; fi
cmp /bin/true "$root/bin/xray"
[[ ${active[vless-reality]} == yes && ${active[vless-ss2022-shadowtls-backend]} == yes && -z ${active[vless-ss2022-shadowtls]:-} ]]
echo "PASS Xray partial stop and bad binary recovery"
install_snell_v6() { cp /bin/false "$root/bin/snell-server-v6"; _save_snell_v6_installed_version "$1"; }
cp /bin/true "$root/bin/snell-server-v6"
_save_snell_v6_installed_version 6.0.0rc
active[vless-snell-v6]=yes
start_fail=vless-snell-v6
if update_snell_v6_core 6.1.0; then exit 1; fi
cmp /bin/true "$root/bin/snell-server-v6"
[[ $(cat "$root/tag") == 6.0.0rc && ${active[vless-snell-v6]} == yes ]]
echo "PASS Snell v6 rollback and version label"
install_mieru() { [[ "$1" == stable && "$2" == true ]]; }
cp /bin/true "$root/bin/mita"
active[instance-a]=yes
active[instance-c]=yes
update_mieru_core
[[ ${active[instance-a]} == yes && ${active[instance-c]} == yes && -z ${active[instance-b]:-} ]]
echo "PASS Mieru stopped instance stays stopped"
printf '%s\n' '#!/bin/sh' 'echo with_v2ray_api' > "$root/bin/sing-box"
chmod +x "$root/bin/sing-box"
get_singbox_protocols() { echo hy2; }
install_singbox() { touch "$root/attempted"; }
if update_singbox_core || [[ -f "$root/attempted" ]]; then exit 1; fi
get_singbox_protocols() { :; }
install_singbox() { cp /bin/true "$root/bin/sing-box"; }
if update_singbox_core; then exit 1; fi
[[ $("$root/bin/sing-box" version) == with_v2ray_api ]]
echo "PASS Sing-box stats retained without active protocols"
_backup_core_binary() { return 1; }
active[vless-singbox]=yes
install_singbox() { exit 2; }
if update_singbox_core; then exit 1; fi
[[ ${active[vless-singbox]} == yes ]]
echo "PASS Sing-box backup failure aborts before stop"
