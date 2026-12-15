#!/system/bin/sh
# HyperOS AOD Helper - late_start service stage (Magisk / KSU / APatch 通用兜底)

MODDIR="${0%/*}"
. "$MODDIR/common.sh"

STATE_DIR="$MODDIR/.state"
AOD_LOG_FILE="$STATE_DIR/runtime.log"

# 等待系统开机完成（最多等待 180 秒，避免常驻阻塞）
i=0
while [ "$(getprop sys.boot_completed 2>/dev/null)" != "1" ] && [ "$i" -lt 90 ]; do
    sleep 2
    i=$((i + 1))
done

if [ "$(getprop sys.boot_completed 2>/dev/null)" = "1" ]; then
    if [ -f "$STATE_DIR/boot_pending" ]; then
        rm -f "$STATE_DIR/boot_pending" 2>/dev/null
        aod_set_description "$MODDIR" "$(aod_format_active_desc "$MODDIR")"
        aod_prewarm_page_cache
        aod_log "service.sh 检测到开机完成，已清除 boot_pending 标记并触发 MIUIAod 文件缓存预热"
    fi
fi
exit 0
