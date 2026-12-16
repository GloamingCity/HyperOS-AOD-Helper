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
        if aod_verify_mounted_active "$MODDIR"; then
            aod_set_description "$MODDIR" "$AOD_BASE_DESC"
            aod_prewarm_page_cache
            aod_log "service.sh 检测到开机完成: 挂载与系统界面可见性校验通过，已清除 boot_pending 并触发缓存预热"
        else
            aod_set_description "$MODDIR" "$AOD_UNMOUNTED_DESC"
            aod_verify_proc_xml_active "$MODDIR" "com.android.systemui"
            if [ $? -eq 1 ]; then
                aod_log "service.sh 警告: Root 视角已挂载但 com.android.systemui 进程内不可见(疑似被卸载模块拦截)"
            else
                aod_log "service.sh 警告: 模块已启用但目标 XML 未检测到注入内容"
            fi
        fi
    fi
fi
exit 0
