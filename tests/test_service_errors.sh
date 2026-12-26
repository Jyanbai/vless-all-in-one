#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
CFG=$(mktemp -d)
trap 'rm -rf "$CFG"' EXIT
export TMPDIR=$CFG
DB_FILE=$CFG/db.json
for fn in svc _limited_change_begin _limited_change_commit _limited_change_rollback _mieru_instance_slug _mieru_instance_svc_name _mieru_instance_state_dir _mieru_instance_config_path _mieru_instance_uds_path; do
    source <(sed -n "/^$fn() {/,/^}/p" vless-server.sh | sed "s|/run/|$CFG/run/|g")
done
source <(sed -n '/^create_mieru_instance_service() {/,/^# Create units for every mieru/p' vless-server.sh |
    sed "s|/etc/init.d|$CFG/init|g;s|/etc/systemd/system|$CFG/system|g")
_warn() { :; }
_err() { echo "$*" >&2; }
_ensure_mita_runtime() { :; }
_mieru_prepare_instance_dirs() { :; }
systemctl() { return 1; }
rc-service() { return 1; }
_pgrep() { return 0; }
declare -A SVC_PROC=([vless-mieru-443]=mita)
DISTRO=alpine
case ${1:-all} in
    status)
        if svc status vless-mieru-443; then exit 1; fi ;;
    reload|write)
        DISTRO=debian
        if [[ $1 == reload ]]; then mkdir "$CFG/system"; else systemctl() { :; }; fi
        if create_mieru_instance_service 443; then exit 1; fi ;;
    inventory|missingdb|missingcfg|missingstate|fresh)
        _limited_change_dir=''
        _mieru_list_instance_keys() { echo 443; }
        svc() { [[ $1 == status ]] || touch "$CFG/touched"; }
        echo '{"xray":{"mieru":[{"port":443}]}}' > "$DB_FILE"
        mkdir "$CFG/mieru"; echo old > "$CFG/mieru/live"
        if [[ $1 == inventory || $1 == fresh ]]; then
            _mieru_list_instance_keys() { return 1; }
            if [[ $1 == fresh ]]; then
                echo '{}' > "$DB_FILE"
                _limited_change_begin mieru
                _limited_change_rollback
            elif _limited_change_begin mieru; then exit 1; fi
        else
            _limited_change_begin mieru
            case $1 in
                missingdb) rm "$_limited_change_dir/db.json" ;;
                missingcfg) rm -r "$_limited_change_dir/runtime.dir" ;;
                missingstate) rm "$_limited_change_dir/running" ;;
            esac
            if _limited_change_rollback; then exit 1; fi
            [[ -s "$DB_FILE" && -s "$CFG/mieru/live" && ! -e "$CFG/touched" ]]
        fi ;;
    restore)
        _limited_change_dir=''
        _mieru_list_instance_keys() { printf '%s\n' 443 444 445; }
        declare -A running=([vless-mieru-443]=yes [vless-mieru-445]=yes)
        svc() {
            case $1 in
                status) [[ ${running[$2]:-} == yes ]] ;;
                start|restart) running[$2]=yes ;;
                stop) running[$2]=no ;;
            esac
        }
        echo '{}' > "$DB_FILE"
        mkdir "$CFG/mieru"
        _limited_change_begin mieru
        running=([vless-mieru-444]=yes)
        _limited_change_rollback
        [[ ${running[vless-mieru-443]} == yes && ${running[vless-mieru-445]} == yes && ${running[vless-mieru-444]} == no ]] ;;
    all) for item in status reload write restore inventory missingdb missingcfg missingstate fresh; do bash "$0" "$item"; done; exit 0 ;;
esac
echo "PASS $1"
