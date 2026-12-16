#!/system/bin/sh
# HyperOS AOD Helper - boot-completed stage (KernelSU / APatch)

MODDIR="${0%/*}"
. "$MODDIR/common.sh"

STATE_DIR="$MODDIR/.state"
AOD_LOG_FILE="$STATE_DIR/runtime.log"

rm -f "$STATE_DIR/boot_pending" 2>/dev/null
if aod_verify_mounted_active "$MODDIR"; then
    aod_set_description "$MODDIR" "$AOD_BASE_DESC"
    aod_prewarm_page_cache
    aod_log "boot-completed 到达: 挂载校验通过，已清除 boot_pending 并触发缓存预热"
else
    aod_set_description "$MODDIR" "$AOD_UNMOUNTED_DESC"
    aod_log "boot-completed 警告: 模块已启用但目标 XML 未检测到注入内容，请检查元模块或点击「执行」查看诊断"
fi
exit 0
