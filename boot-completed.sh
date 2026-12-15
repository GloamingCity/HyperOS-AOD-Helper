#!/system/bin/sh
# HyperOS AOD Helper - boot-completed stage (KernelSU / APatch)

MODDIR="${0%/*}"
. "$MODDIR/common.sh"

STATE_DIR="$MODDIR/.state"
AOD_LOG_FILE="$STATE_DIR/runtime.log"

rm -f "$STATE_DIR/boot_pending" 2>/dev/null
aod_set_description "$MODDIR" "$(aod_format_active_desc "$MODDIR")"
aod_prewarm_page_cache
aod_log "boot-completed 到达，已清除 boot_pending 标记并触发 MIUIAod 文件缓存预热"
exit 0
