#!/system/bin/sh
# HyperOS AOD Helper - post-fs-data stage
# 1. 单标记防砖保护：若上次开机未完成，自动禁用并跳过挂载
# 2. 元模块优先 + 自挂载兜底 + OTA 升级后 XML 哈希检测自动同步

MODDIR="${0%/*}"
. "$MODDIR/common.sh"

STATE_DIR="$MODDIR/.state"
mkdir -p "$STATE_DIR" 2>/dev/null
AOD_LOG_FILE="$STATE_DIR/runtime.log"
BOOT_PENDING="$STATE_DIR/boot_pending"

# ---- 1. 极简单标记防砖检查 ----
if [ -f "$BOOT_PENDING" ]; then
    aod_log "检测到上次开机未完成 (boot_pending 仍存在)，触发防砖保护并自动禁用模块"
    rm -f "$BOOT_PENDING"
    aod_clear_mount_tree "$MODDIR"
    touch "$MODDIR/disable"
    aod_set_description "$MODDIR" "$AOD_FAILSAFE_DESC"
    exit 0
fi

# ---- 2. 检查是否需要重新同步 (OTA 升级 / 元模块增删切换 / RRO 状态变更 / 文件缺失) ----
NEED_REBUILD=0

DEV="$(aod_get_device)"
SRC_XML="$(aod_find_device_feature_xml "$DEV")"
CUR_STRATEGY="$(aod_detect_mount_strategy)"
CUR_META="$(aod_get_active_metamodule)"
LAST_STRATEGY="$(cat "$STATE_DIR/mount_strategy" 2>/dev/null)"
LAST_META="$(cat "$STATE_DIR/meta_id" 2>/dev/null)"
LAST_HASH="$(cat "$STATE_DIR/orig_xml.sha256" 2>/dev/null)"
LAST_RRO="$(cat "$STATE_DIR/use_rro" 2>/dev/null)"

WANT_RRO="0"
if aod_should_enable_rro "$MODDIR" && [ -f "$MODDIR/assets/$AOD_RRO_FILENAME" ]; then
    WANT_RRO="1"
fi

if [ -z "$SRC_XML" ]; then
    aod_log "启动期未找到原机 device_features XML，自动禁用模块"
    aod_clear_mount_tree "$MODDIR"
    touch "$MODDIR/disable"
    aod_set_description "$MODDIR" "$AOD_FAILSAFE_DESC"
    exit 0
fi

XML_REL="$(aod_target_rel_path "$SRC_XML" "$CUR_STRATEGY")"
if [ ! -f "$MODDIR/$XML_REL" ]; then
    NEED_REBUILD=1
elif [ "$CUR_STRATEGY" != "$LAST_STRATEGY" ] || [ "$CUR_META" != "$LAST_META" ]; then
    aod_log "检测到挂载环境变更: strategy($LAST_STRATEGY->$CUR_STRATEGY) meta($LAST_META->$CUR_META)"
    NEED_REBUILD=1
elif [ "$WANT_RRO" != "$LAST_RRO" ]; then
    aod_log "检测到 RRO 启用状态变更: $LAST_RRO -> $WANT_RRO"
    NEED_REBUILD=1
elif ! grep -qF "$AOD_MARKER" "$SRC_XML" 2>/dev/null; then
    if [ "$LAST_HASH" = "REBUILD_ON_BOOT" ]; then
        aod_log "覆盖升级后首次启动，重新校对原机 XML 配置"
        NEED_REBUILD=1
    else
        CUR_HASH="$(aod_calc_hash "$SRC_XML")"
        if [ -n "$CUR_HASH" ] && [ "$CUR_HASH" != "$LAST_HASH" ]; then
            aod_log "检测到系统 OTA 更新 (原机 XML 哈希变化)，重新生成配置"
            NEED_REBUILD=1
        fi
    fi
fi

if [ "$NEED_REBUILD" = "1" ]; then
    if ! aod_prepare_files "$MODDIR"; then
        aod_log "启动期同步配置失败 ($AOD_LAST_ERR)，触发防砖保护并自动禁用模块"
        aod_clear_mount_tree "$MODDIR"
        touch "$MODDIR/disable"
        aod_set_description "$MODDIR" "$AOD_FAILSAFE_DESC"
        exit 0
    fi
else
    # 确保 Hybrid Mount / Magic Mount / Mountify / meta-overlayfs 的软链存在
    aod_sync_partition_symlinks "$MODDIR" "$CUR_STRATEGY"
fi

# ---- 3. 若处于无元模块兜底模式，立刻执行模块自挂载 ----
if [ "$CUR_STRATEGY" = "self_mount" ]; then
    if ! aod_do_self_mount "$MODDIR"; then
        aod_log "自挂载兜底执行失败"
    fi
fi

# ---- 4. 写入本次启动待确认标记（开机完成后由 boot-completed.sh / service.sh 清除）----
touch "$BOOT_PENDING" 2>/dev/null
aod_log "post-fs-data 完成 (strategy=$CUR_STRATEGY, meta=$(aod_format_metamodule_name "$CUR_META"))，已设置 boot_pending 标记"
exit 0
