#!/system/bin/sh
# HyperOS AOD Helper - post-fs-data stage
# 1. 强落盘阶段防砖保护：入口先判上次 boot_pending；通过后立即写新标记并 sync 落盘，再执行同步/挂载/属性写入
# 2. 启动期底层全屏AOD能力校验，杜绝不兼容系统强行挂载导致卡屏
# 3. 元模块优先 + 自挂载兜底 + OTA 升级后 XML / 传感器配置哈希检测自动同步

MODDIR="${0%/*}"
. "$MODDIR/common.sh"

STATE_DIR="$MODDIR/.state"
mkdir -p "$STATE_DIR" 2>/dev/null
AOD_LOG_FILE="$STATE_DIR/runtime.log"
BOOT_PENDING="$STATE_DIR/boot_pending"
CUR_BOOT_ID="$(aod_get_boot_id)"

# ---- 1. 强落盘阶段防砖检查（最先执行，触发后零改动退出） ----
if [ -f "$BOOT_PENDING" ]; then
    PENDING_BOOT_ID="$(aod_read_kv "$BOOT_PENDING" "boot_id")"
    if [ -z "$PENDING_BOOT_ID" ] || [ -z "$CUR_BOOT_ID" ] || [ "$PENDING_BOOT_ID" != "$CUR_BOOT_ID" ]; then
        PENDING_STAGE="$(aod_read_kv "$BOOT_PENDING" "stage")"
        PENDING_STRAT="$(aod_read_kv "$BOOT_PENDING" "strategy")"
        PENDING_META="$(aod_read_kv "$BOOT_PENDING" "meta")"
        PENDING_RRO="$(aod_read_kv "$BOOT_PENDING" "rro")"
        FAIL_DESC="$(aod_format_failsafe_desc "$BOOT_PENDING")"
        aod_log "检测到上次开机未完成 (stage=${PENDING_STAGE:-unknown}, strategy=${PENDING_STRAT:-?}, meta=${PENDING_META:-?}, rro=${PENDING_RRO:-?})，触发防砖保护并自动禁用模块"
        rm -f "$BOOT_PENDING" 2>/dev/null
        aod_clear_mount_tree "$MODDIR"
        aod_restore_nonui_persist "$MODDIR"
        touch "$MODDIR/disable" 2>/dev/null
        aod_set_description "$MODDIR" "$FAIL_DESC"
        sync 2>/dev/null || true
        exit 0
    fi
fi

# ---- 2. 提前写入本次开机 boot_pending (stage=init) 并立刻 sync 落盘 ----
CUR_STRATEGY="$(aod_detect_mount_strategy)"
CUR_META="$(aod_get_active_metamodule)"
CUR_META_NAME="$(aod_format_metamodule_name "$CUR_META")"
LAST_RRO="$(cat "$STATE_DIR/use_rro" 2>/dev/null | tr -d '\r\n')"
HIDE_DOTS="$(cat "$STATE_DIR/hide_prox_dots" 2>/dev/null | tr -d '\r\n')"
[ "$HIDE_DOTS" = "1" ] || HIDE_DOTS="0"

aod_write_boot_stage "$STATE_DIR" "init" "$CUR_STRATEGY" "$CUR_META_NAME" "${LAST_RRO:-0}" "$HIDE_DOTS"

# ---- 3. 启动期底层兼容性核验（拦截底层无全屏AOD支持的系统；天玑+LSPosed 伴侣放行由阶段防砖保底） ----
aod_check_sf_fullscreen_support
if [ $? -eq 1 ]; then
    MTK_BYPASS="$(cat "$STATE_DIR/mtk_sf_bypass" 2>/dev/null | tr -d '\r\n')"
    if [ "$MTK_BYPASS" = "1" ] && aod_is_mtk_device && aod_has_lsposed; then
        aod_log "启动期检测到天玑系统底层未内置全屏AOD接口（如 HyperOS 3），已检测到 LSPosed 环境，放行并交由天玑伴侣 Hook 接管"
    else
        aod_log "启动期检测到 libmisurfaceflinger.so 未内置全屏AOD支持，触发防砖保护并自动禁用模块"
        rm -f "$BOOT_PENDING" 2>/dev/null
        aod_clear_mount_tree "$MODDIR"
        aod_restore_nonui_persist "$MODDIR"
        touch "$MODDIR/disable" 2>/dev/null
        aod_set_description "$MODDIR" "❌ 已触发防砖保护并自动禁用（系统底层未内置全屏AOD支持）。"
        sync 2>/dev/null || true
        exit 0
    fi
fi

# ---- 4. 检查是否需要重新同步 (OTA 升级 / 元模块增删切换 / RRO 或光点选项变更 / 文件缺失) ----
NEED_REBUILD=0

DEV="$(aod_get_device)"
SRC_XML="$(aod_find_device_feature_xml "$DEV")"
LAST_STRATEGY="$(cat "$STATE_DIR/mount_strategy" 2>/dev/null)"
LAST_META="$(cat "$STATE_DIR/meta_id" 2>/dev/null)"
LAST_HASH="$(cat "$STATE_DIR/orig_xml.sha256" 2>/dev/null)"
LAST_NONUI_HASH="$(cat "$STATE_DIR/orig_nonui.sha256" 2>/dev/null)"
SRC_NONUI=""
if [ "$HIDE_DOTS" = "1" ]; then
    SRC_NONUI="$(aod_find_nonui_json)"
fi

WANT_RRO="0"
if aod_should_enable_rro "$MODDIR" && [ -f "$MODDIR/assets/$AOD_RRO_FILENAME" ]; then
    WANT_RRO="1"
fi

if [ -z "$SRC_XML" ]; then
    aod_log "启动期未找到原机 device_features XML，自动禁用模块"
    rm -f "$BOOT_PENDING" 2>/dev/null
    aod_clear_mount_tree "$MODDIR"
    aod_restore_nonui_persist "$MODDIR"
    touch "$MODDIR/disable" 2>/dev/null
    aod_set_description "$MODDIR" "❌ 已触发防砖保护并自动禁用（未找到原机设备配置文件）。"
    sync 2>/dev/null || true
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

# 检查隐藏小白点所需的 oem_nonui.json 是否缺失或随系统 OTA 发生变更
if [ "$NEED_REBUILD" = "0" ] && [ "$HIDE_DOTS" = "1" ] && [ -n "$SRC_NONUI" ]; then
    if aod_nonui_needs_bind_mount "$SRC_NONUI" "$CUR_STRATEGY"; then
        NONUI_REL=".payload${SRC_NONUI}"
    else
        NONUI_REL="$(aod_target_rel_path "$SRC_NONUI" "$CUR_STRATEGY")"
    fi
    if [ ! -f "$MODDIR/$NONUI_REL" ]; then
        aod_log "检测到 oem_nonui.json 挂载文件缺失，重新生成配置"
        NEED_REBUILD=1
    elif ! aod_nonui_is_disabled "$SRC_NONUI"; then
        if [ "$LAST_NONUI_HASH" = "REBUILD_ON_BOOT" ]; then
            aod_log "覆盖升级后首次启动，重新校对原机 oem_nonui.json 配置"
            NEED_REBUILD=1
        else
            CUR_NONUI_HASH="$(aod_calc_hash "$SRC_NONUI")"
            if [ -n "$CUR_NONUI_HASH" ] && [ "$CUR_NONUI_HASH" != "$LAST_NONUI_HASH" ]; then
                aod_log "检测到系统 OTA 更新 (oem_nonui.json 哈希变化)，重新生成配置"
                NEED_REBUILD=1
            fi
        fi
    fi
fi

if [ "$NEED_REBUILD" = "1" ]; then
    aod_update_boot_stage "$STATE_DIR" "prepare"
    if ! aod_prepare_files "$MODDIR"; then
        aod_log "启动期同步配置失败 ($AOD_LAST_ERR)，触发防砖保护并自动禁用模块"
        rm -f "$BOOT_PENDING" 2>/dev/null
        aod_clear_mount_tree "$MODDIR"
        aod_restore_nonui_persist "$MODDIR"
        touch "$MODDIR/disable" 2>/dev/null
        aod_set_description "$MODDIR" "❌ 已触发防砖保护并自动禁用（启动期同步配置失败）。"
        sync 2>/dev/null || true
        exit 0
    fi
else
    # 确保 Hybrid Mount / Magic Mount / Mountify / meta-overlayfs 的软链存在
    aod_sync_partition_symlinks "$MODDIR" "$CUR_STRATEGY"
fi

# 读取同步后的最新状态
USE_RRO="$(cat "$STATE_DIR/use_rro" 2>/dev/null | tr -d '\r\n')"
HIDE_DOTS="$(cat "$STATE_DIR/hide_prox_dots" 2>/dev/null | tr -d '\r\n')"
SRC_NONUI="$(cat "$STATE_DIR/src_nonui" 2>/dev/null)"

# ---- 5. 若处于无元模块兜底模式，立刻执行模块自挂载 ----
if [ "$CUR_STRATEGY" = "self_mount" ]; then
    if ! aod_do_self_mount "$MODDIR"; then
        aod_log "自挂载兜底执行失败"
    fi
fi

# 若启用了隐藏小白点且当前框架无法原生挂载 /odm（如 self_mount 或无 /system/odm 软链的 Magisk），在 early-boot 前执行单文件 bind 挂载
if [ "$HIDE_DOTS" = "1" ] && [ -n "$SRC_NONUI" ]; then
    if aod_nonui_needs_bind_mount "$SRC_NONUI" "$CUR_STRATEGY"; then
        aod_update_boot_stage "$STATE_DIR" "mount_nonui"
        aod_bind_mount_nonui "$MODDIR" || true
    fi
fi

# ---- 6. 动态解除 LTPS 时长限制（放在防砖检查之后，确保触发防砖时零属性改动） ----
aod_update_boot_stage "$STATE_DIR" "resetprop"
if ! aod_resetprop ro.vendor.mi_sf.ltps.support false; then
    aod_log "警告: resetprop 设置 ro.vendor.mi_sf.ltps.support=false 失败"
fi

# ---- 7. 更新阶段为 post_fs_done 并强制 sync 落盘（开机完成后由 boot-completed.sh / service.sh 清除） ----
aod_write_boot_stage "$STATE_DIR" "post_fs_done" "$CUR_STRATEGY" "$CUR_META_NAME" "${USE_RRO:-0}" "${HIDE_DOTS:-0}"
aod_log "post-fs-data 完成 (strategy=$CUR_STRATEGY, meta=$CUR_META_NAME, rro=${USE_RRO:-0}, hide_dots=${HIDE_DOTS:-0})，已落盘 boot_pending(post_fs_done)"
exit 0
