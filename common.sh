#!/system/bin/sh
# HyperOS AOD Helper - Shared helper functions
# Author: GloamingCity

AOD_MARKER="<!-- hyperos-aod-helper -->"
AOD_RRO_FILENAME="FullAodCompatOverlay.apk"
AOD_RRO_PKG="io.github.hyperos.aod.helper"
AOD_MTK_LSP_FILENAME="MtkAodCompanion.apk"
AOD_MTK_LSP_K60U_FILENAME="MtkAodCompanion_K60U.apk"
AOD_MTK_LSP_PKG="io.github.hyperos.aod.helper.mtk"
AOD_MTK_LSP_NAME="HyperOS AOD Helper (天玑伴侣)"
AOD_NONUI_PERSIST="/mnt/vendor/persist/sensors/registry/registry/oem_nonui.json.oem_nonui.feature"
AOD_BASE_DESC="✅ 为小米和红米 LTPS 及部分旧款 LTPO 机型解锁全屏AOD。"
AOD_FAILSAFE_DESC="❌ 已触发防砖保护并自动禁用。"
AOD_UNMOUNTED_DESC="⚠️ 模块已启用但配置未生效，请点击「执行」查看诊断。"
AOD_SF_UNSUPPORTED_ERR="当前系统底层未内置全屏AOD支持，请先升级至最新系统后重试。若升级后仍提示不支持，说明官方尚未为该机型下放底层支持，模块无法适配。"
AOD_MTK_OS3_NO_LSP_ERR="当前为天玑机型且系统底层未内置全屏AOD支持（如 HyperOS 3），未检测到 LSPosed 框架；请先安装 LSPosed 后再刷入本模块，或升级至 HyperOS 4 后重试。"

aod_log() {
    local ts
    ts="$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null)"
    [ -n "$AOD_LOG_FILE" ] && printf '[%s] %s\n' "$ts" "$1" >> "$AOD_LOG_FILE" 2>/dev/null
}

aod_get_prop() {
    getprop "$1" 2>/dev/null | tr -d '\r\n'
}

aod_resetprop() {
    local key="$1"
    local val="$2"
    local rp=""
    if command -v resetprop >/dev/null 2>&1; then
        rp="$(command -v resetprop)"
    elif [ -x "/data/adb/ksu/bin/resetprop" ]; then
        rp="/data/adb/ksu/bin/resetprop"
    elif [ -x "/data/adb/ap/bin/resetprop" ]; then
        rp="/data/adb/ap/bin/resetprop"
    elif command -v magisk >/dev/null 2>&1; then
        magisk resetprop -n "$key" "$val" 2>/dev/null || magisk resetprop "$key" "$val" 2>/dev/null
        return $?
    fi
    [ -n "$rp" ] || return 1
    "$rp" -n "$key" "$val" 2>/dev/null || "$rp" "$key" "$val" 2>/dev/null
}

aod_get_boot_id() {
    [ -r /proc/sys/kernel/random/boot_id ] && tr -d '\r\n' < /proc/sys/kernel/random/boot_id 2>/dev/null || true
}

aod_is_overlay_mount() {
    local target="$1"
    awk -v t="$target" '$2 == t && $3 == "overlay" { found=1; exit 0 } END { exit(found ? 0 : 1) }' /proc/mounts 2>/dev/null
}

# 定位小米 SurfaceFlinger 扩展库 libmisurfaceflinger.so
aod_find_misurfaceflinger_lib() {
    local lib
    for lib in \
        /system_ext/lib64/libmisurfaceflinger.so \
        /system/lib64/libmisurfaceflinger.so \
        /product/lib64/libmisurfaceflinger.so \
        /system_ext/lib/libmisurfaceflinger.so \
        /system/lib/libmisurfaceflinger.so; do
        [ -f "$lib" ] && { printf '%s' "$lib"; return 0; }
    done
    return 1
}

# 检测系统底层 libmisurfaceflinger.so 是否内置全屏AOD支持
# 返回: 0=已内置, 1=明确未内置(如天玑 HyperOS 3), 2=未找到该库(跳过拦截)
aod_check_sf_fullscreen_support() {
    local sf_lib
    sf_lib="$(aod_find_misurfaceflinger_lib)" || return 2
    if grep -qF "notifyKernelFullscreenAOD" "$sf_lib" 2>/dev/null || \
       grep -qF "isFullScreenAOD" "$sf_lib" 2>/dev/null || \
       grep -qF "FULL_SCREEN_AOD" "$sf_lib" 2>/dev/null || \
       grep -qF "fullscreen AOD" "$sf_lib" 2>/dev/null; then
        return 0
    fi
    return 1
}

# 原子写入开机防砖阶段标记并立即 sync 落盘（防止 F2FS nobarrier 断电丢缓存）
aod_write_boot_stage() {
    local state_dir="$1"
    local stage="$2"
    local strategy="$3"
    local meta_name="$4"
    local use_rro="$5"
    local hide_dots="$6"
    local bid tmp dst

    mkdir -p "$state_dir" 2>/dev/null
    bid="$(aod_get_boot_id)"
    dst="$state_dir/boot_pending"
    tmp="${dst}.tmp"
    {
        printf 'boot_id=%s\n' "$bid"
        printf 'stage=%s\n' "$stage"
        printf 'strategy=%s\n' "$strategy"
        printf 'meta=%s\n' "$meta_name"
        printf 'rro=%s\n' "$use_rro"
        printf 'dots=%s\n' "$hide_dots"
    } > "$tmp" 2>/dev/null && mv -f "$tmp" "$dst" 2>/dev/null
    sync 2>/dev/null || true
}

# 更新已有 boot_pending 中的 stage 字段并立即 sync 落盘
aod_update_boot_stage() {
    local state_dir="$1"
    local new_stage="$2"
    local dst="$state_dir/boot_pending"
    local tmp="${dst}.tmp"
    [ -f "$dst" ] || return 0

    if awk -v s="$new_stage" '
        BEGIN { done=0 }
        /^stage=/ { print "stage=" s; done=1; next }
        { print }
        END { if (!done) print "stage=" s }
    ' "$dst" > "$tmp" 2>/dev/null && [ -s "$tmp" ]; then
        mv -f "$tmp" "$dst" 2>/dev/null
    else
        rm -f "$tmp" 2>/dev/null
    fi
    sync 2>/dev/null || true
}

aod_read_kv() {
    local file="$1"
    local key="$2"
    [ -f "$file" ] || return 1
    awk -F= -v k="$key" '$1 == k { print substr($0, length(k) + 2); exit }' "$file" 2>/dev/null | tr -d '\r\n'
}

# 根据残留的 boot_pending 阶段标记生成带故障线索的模块描述（禁用态下管理器列表仍可见）
aod_format_failsafe_desc() {
    local pending_file="$1"
    local stage strategy meta rro stage_txt mount_txt rro_txt

    stage="$(aod_read_kv "$pending_file" "stage")"
    strategy="$(aod_read_kv "$pending_file" "strategy")"
    meta="$(aod_read_kv "$pending_file" "meta")"
    rro="$(aod_read_kv "$pending_file" "rro")"

    case "$stage" in
        init|prepare)
            stage_txt="配置同步阶段异常"
            ;;
        mount_xml)
            stage_txt="XML自挂载阶段异常"
            ;;
        mount_rro)
            stage_txt="RRO自挂载阶段异常"
            ;;
        mount_nonui)
            stage_txt="传感器挂载阶段异常"
            ;;
        resetprop)
            stage_txt="属性写入阶段异常"
            ;;
        post_fs_done)
            stage_txt="疑似卡第一屏/挂载期"
            ;;
        late_start)
            stage_txt="疑似卡第二屏/系统启动期"
            ;;
        *)
            stage_txt="开机未完成"
            ;;
    esac

    case "$strategy" in
        magisk)
            mount_txt="Magisk"
            ;;
        self_mount)
            mount_txt="自挂载兜底"
            ;;
        meta_root|meta_system_link)
            mount_txt="${meta:-元模块}"
            ;;
        *)
            mount_txt="${meta:-未知}"
            ;;
    esac

    if [ "$rro" = "1" ]; then
        rro_txt="开"
    elif [ "$rro" = "0" ]; then
        rro_txt="关"
    else
        rro_txt="?"
    fi

    printf '❌ 已触发防砖保护并自动禁用（%s | 方式: %s | RRO=%s）。' "$stage_txt" "$mount_txt" "$rro_txt"
}

aod_get_device() {
    local dev
    for key in ro.product.device ro.product.vendor.device ro.product.odm.device ro.product.system.device; do
        dev="$(aod_get_prop "$key")"
        [ -n "$dev" ] && { printf '%s' "$dev"; return 0; }
    done
    return 1
}

# 判断当前设备是否为联发科天玑平台 (MTK)
aod_is_mtk_device() {
    local val lower
    for key in ro.hardware ro.board.platform ro.soc.manufacturer ro.hardware.chipname; do
        val="$(aod_get_prop "$key")"
        [ -n "$val" ] || continue
        lower="$(printf '%s' "$val" | tr 'A-Z' 'a-z')"
        case "$lower" in
            mt*|*mediatek*|*mtk*)
                return 0
                ;;
        esac
    done
    return 1
}

# 判断当前设备是否为红米 K60 Ultra (corot)
aod_is_k60_ultra() {
    local dev lower
    dev="$(aod_get_device)"
    lower="$(printf '%s' "$dev" | tr 'A-Z' 'a-z')"
    [ "$lower" = "corot" ] && return 0
    return 1
}

# 检测系统是否已安装并启用 LSPosed 框架（兼容官方 / JingMatrix / Zygisk / ReZygisk 等变体）
aod_has_lsposed() {
    local d prop id_val name_val combined found_disabled=0
    for d in /data/adb/modules/*; do
        [ -d "$d" ] || continue
        prop="$d/module.prop"
        [ -f "$prop" ] || continue
        id_val="$(awk -F= '/^id=/{print $2; exit}' "$prop" 2>/dev/null | tr 'A-Z' 'a-z' | tr -d '\r\n')"
        name_val="$(awk -F= '/^name=/{print $2; exit}' "$prop" 2>/dev/null | tr 'A-Z' 'a-z' | tr -d '\r\n')"
        combined="${id_val} ${name_val}"
        case "$combined" in
            *lsposed*|*lspd*)
                if [ ! -f "$d/disable" ] && [ ! -f "$d/remove" ]; then
                    return 0
                fi
                found_disabled=1
                ;;
        esac
    done

    # 兜底：若存在已生成的 LSPosed 数据库且未发现被禁用的 LSPosed 模块目录
    if [ "$found_disabled" = "0" ] && [ -f "/data/adb/lspd/config/modules_config.db" ]; then
        return 0
    fi
    return 1
}

# 检测天玑伴侣 LSPosed APK 是否已安装
aod_is_mtk_lsp_installed() {
    if command -v pm >/dev/null 2>&1; then
        pm path "$AOD_MTK_LSP_PKG" 2>/dev/null | grep -q '^package:' && return 0
    fi
    if command -v dumpsys >/dev/null 2>&1; then
        dumpsys package "$AOD_MTK_LSP_PKG" 2>/dev/null | grep -q "Package \[$AOD_MTK_LSP_PKG\]" && return 0
    fi
    return 1
}

# 获取天玑伴侣 APK 已安装版本名
aod_get_mtk_lsp_version() {
    dumpsys package "$AOD_MTK_LSP_PKG" 2>/dev/null | awk -F= '/versionName=/{print $2; exit}' | tr -d '\r\n'
}

# 按机型返回对应的天玑伴侣 APK 文件名（红米 K60 Ultra 推荐作用域含系统界面，其余天玑仅含系统框架）
aod_get_mtk_lsp_filename() {
    if aod_is_k60_ultra; then
        printf '%s' "$AOD_MTK_LSP_K60U_FILENAME"
    else
        printf '%s' "$AOD_MTK_LSP_FILENAME"
    fi
}

# 安装或覆盖升级内置天玑伴侣 LSPosed APK（经 /data/local/tmp 中转避免 /data/adb 权限受限）
aod_install_mtk_lsp_apk() {
    local moddir="$1"
    local apk_name src_apk tmp_apk out rc
    apk_name="$(aod_get_mtk_lsp_filename)"
    src_apk="$moddir/assets/$apk_name"
    tmp_apk="/data/local/tmp/$apk_name"

    [ -f "$src_apk" ] || { aod_log "天玑伴侣 APK 不存在: $src_apk"; return 1; }
    command -v pm >/dev/null 2>&1 || { aod_log "pm 命令不可用，无法在当前阶段安装伴侣 APK"; return 1; }

    cp -f "$src_apk" "$tmp_apk" 2>/dev/null || { aod_log "复制天玑伴侣 APK 到临时目录失败"; return 1; }
    chmod 0644 "$tmp_apk" 2>/dev/null
    chcon u:object_r:shell_data_file:s0 "$tmp_apk" 2>/dev/null || true

    out="$(pm install -r "$tmp_apk" 2>&1)"
    rc=$?
    if [ "$rc" -ne 0 ] && command -v cmd >/dev/null 2>&1; then
        out="$(cmd package install -r "$tmp_apk" 2>&1)"
        rc=$?
    fi
    rm -f "$tmp_apk" 2>/dev/null

    if [ "$rc" -eq 0 ] && aod_is_mtk_lsp_installed; then
        aod_log "已成功安装天玑伴侣 LSPosed APK ($apk_name / $AOD_MTK_LSP_PKG)"
        return 0
    fi
    aod_log "安装天玑伴侣 APK 失败 (rc=$rc, file=$apk_name): ${out:-unknown}"
    return 1
}

aod_detect_root_manager() {
    if [ "$KSU" = "true" ] || [ -d "/data/adb/ksu" ] || [ -x "/data/adb/ksud" ]; then
        printf 'KernelSU'
    elif [ "$APATCH" = "true" ] || [ -d "/data/adb/ap" ] || [ -x "/data/adb/apd" ]; then
        printf 'APatch'
    elif [ -d "/data/adb/magisk" ] || command -v magisk >/dev/null 2>&1; then
        printf 'Magisk'
    else
        printf 'Unknown'
    fi
}

# 返回当前已启用的元模块 ID；若未安装或已禁用返回 none
aod_get_active_metamodule() {
    local real_dir=""
    local meta_id=""

    if [ -L "/data/adb/metamodule" ] || [ -d "/data/adb/metamodule" ]; then
        real_dir="$(readlink -f /data/adb/metamodule 2>/dev/null)"
        if [ -d "$real_dir" ] && [ ! -f "$real_dir/disable" ] && [ ! -f "$real_dir/remove" ]; then
            if [ -f "$real_dir/module.prop" ]; then
                meta_id="$(awk -F= '/^id=/{print $2; exit}' "$real_dir/module.prop" 2>/dev/null | tr -d '\r\n')"
            fi
            [ -z "$meta_id" ] && meta_id="$(basename "$real_dir" 2>/dev/null)"
            if [ -n "$meta_id" ]; then
                printf '%s' "$meta_id"
                return 0
            fi
        fi
    fi

    # 兼容独立安装的 Mountify 模块（非 /data/adb/metamodule 软链形式）
    if [ -d "/data/adb/modules/mountify" ] && [ ! -f "/data/adb/modules/mountify/disable" ] && [ ! -f "/data/adb/modules/mountify/remove" ]; then
        printf 'mountify'
        return 0
    fi

    printf 'none'
    return 0
}

# 返回元模块状态描述（用于诊断：已启用 / 已禁用 / 未安装）
aod_get_metamodule_status() {
    local real_dir=""
    if [ -L "/data/adb/metamodule" ] || [ -d "/data/adb/metamodule" ]; then
        real_dir="$(readlink -f /data/adb/metamodule 2>/dev/null)"
        if [ ! -d "$real_dir" ]; then
            printf '悬空链接'
        elif [ -f "$real_dir/disable" ]; then
            printf '已禁用'
        elif [ -f "$real_dir/remove" ]; then
            printf '待卸载'
        else
            printf '已启用'
        fi
        return 0
    fi
    if [ -d "/data/adb/modules/mountify" ]; then
        if [ -f "/data/adb/modules/mountify/disable" ]; then
            printf '已禁用'
        else
            printf '已启用'
        fi
        return 0
    fi
    printf '未安装'
}

aod_format_metamodule_name() {
    local meta="$1"
    case "$meta" in
        nomount|meta-nomount|*nomount*)
            printf 'NoMount'
            ;;
        hybrid_mount|meta-hybrid_mount|meta-hybrid|*hybrid*)
            printf 'Hybrid Mount'
            ;;
        mountify|mountify-rs|*mountify*)
            printf 'Mountify'
            ;;
        magic_mount|meta-magic_mount|meta-magic_mount-rs|magic_mount_rs|meta-mm|mmrs|*magic_mount*)
            printf 'Magic Mount'
            ;;
        meta-overlayfs|*overlayfs*)
            printf 'meta-overlayfs'
            ;;
        none|'')
            printf '未安装'
            ;;
        *)
            printf '%s' "$meta"
            ;;
    esac
}

# 判定挂载策略：
#   magisk           : Magisk 原生 Magic Mount ($MODDIR/system/product/...)
#   meta_root        : NoMount 独立分区根布局 ($MODDIR/product/...)
#   meta_system_link : Hybrid Mount / Magic Mount / Mountify / meta-overlayfs ($MODDIR/system/product/... + $MODDIR/product -> ./system/product)
#   self_mount       : 无可用元模块时的模块自挂载兜底 ($MODDIR/.payload/product/... + post-fs-data 中 mount --bind / overlay)
aod_detect_mount_strategy() {
    local root_mgr meta
    root_mgr="$(aod_detect_root_manager)"
    if [ "$root_mgr" = "Magisk" ]; then
        printf 'magisk'
        return 0
    fi

    meta="$(aod_get_active_metamodule)"
    if [ "$meta" = "none" ] || [ -z "$meta" ]; then
        printf 'self_mount'
        return 0
    fi

    case "$meta" in
        nomount|meta-nomount|*nomount*)
            printf 'meta_root'
            ;;
        *)
            printf 'meta_system_link'
            ;;
    esac
}

aod_format_strategy_desc() {
    local strategy="$1"
    local meta_name="$2"
    case "$strategy" in
        magisk)
            printf 'Magisk 原生挂载'
            ;;
        meta_root)
            printf '元模块挂载 (%s)' "$meta_name"
            ;;
        meta_system_link)
            printf '元模块挂载 (%s)' "$meta_name"
            ;;
        self_mount)
            printf '模块自挂载兜底 (无可用元模块)'
            ;;
        *)
            printf '%s' "$strategy"
            ;;
    esac
}

aod_target_rel_path() {
    local real_path="$1"
    local strategy="$2"
    case "$real_path" in
        /system/*)
            if [ "$strategy" = "self_mount" ]; then
                printf '.payload%s' "$real_path"
            else
                printf '%s' "${real_path#/}"
            fi
            ;;
        /product/*|/system_ext/*|/vendor/*|/odm/*|/mi_ext/*)
            case "$strategy" in
                meta_root)
                    printf '%s' "${real_path#/}"
                    ;;
                self_mount)
                    printf '.payload%s' "$real_path"
                    ;;
                *)
                    printf 'system%s' "$real_path"
                    ;;
            esac
            ;;
        *)
            return 1
            ;;
    esac
}

aod_clear_mount_tree() {
    local moddir="$1"
    rm -rf \
        "$moddir/system" \
        "$moddir/product" \
        "$moddir/system_ext" \
        "$moddir/vendor" \
        "$moddir/odm" \
        "$moddir/mi_ext" \
        "$moddir/.payload" 2>/dev/null
}

# 为 Hybrid Mount / Magic Mount / Mountify / meta-overlayfs 创建顶层分区兼容软链
# (与 meta-hybrid_mount / meta-magic_mount-rs 的 metainstall.sh 规范保持完全一致；
#  对 odm 等无 /system/odm 软链但存在独立 /odm 分区的机型也同步创建顶层软链)
aod_sync_partition_symlinks() {
    local moddir="$1"
    local strategy="$2"
    [ "$strategy" = "meta_system_link" ] || return 0

    local part
    for part in product system_ext vendor odm mi_ext; do
        if [ -d "$moddir/system/$part" ] && [ -d "/$part" ]; then
            if [ -L "/system/$part" ] || [ "$part" = "odm" ]; then
                if [ ! -e "$moddir/$part" ] && [ ! -L "$moddir/$part" ]; then
                    ln -sf "./system/$part" "$moddir/$part" 2>/dev/null
                fi
            fi
        fi
    done
}

aod_find_device_feature_xml() {
    local dev="$1"
    local cand=""
    for cand in \
        "/product/etc/device_features/${dev}.xml" \
        "/system/etc/device_features/${dev}.xml" \
        "/vendor/etc/device_features/${dev}.xml"; do
        if [ -f "$cand" ]; then
            printf '%s' "$cand"
            return 0
        fi
    done

    # 兜底：若 /product/etc/device_features 下存在唯一 XML 文件
    local count=0
    local found=""
    for cand in /product/etc/device_features/*.xml; do
        [ -f "$cand" ] || continue
        count=$((count + 1))
        found="$cand"
    done
    if [ "$count" -eq 1 ] && [ -n "$found" ]; then
        printf '%s' "$found"
        return 0
    fi
    return 1
}

aod_calc_hash() {
    local file="$1"
    if command -v sha256sum >/dev/null 2>&1; then
        sha256sum "$file" 2>/dev/null | awk '{print $1}'
    elif command -v md5sum >/dev/null 2>&1; then
        md5sum "$file" 2>/dev/null | awk '{print $1}'
    else
        wc -c < "$file" 2>/dev/null | tr -d ' '
    fi
}

aod_is_fold_device() {
    local xml_path="$1"
    local multi_disp
    multi_disp="$(aod_get_prop persist.sys.muiltdisplay_type)"
    if [ "$multi_disp" = "2" ]; then
        return 0
    fi
    if grep -qE 'inner_screen|is_fold' "$xml_path" 2>/dev/null; then
        return 0
    fi
    return 1
}

# 精准判定当前设备是否为 LTPO 屏幕（兼容新旧 LTPO 机型，如 Xiaomi 13 Pro 等）
aod_is_ltpo_device() {
    # 1. 若设备树已明确标注 LTPS 背板，直接排除
    local bp_file bp_val
    for bp_file in $(find /proc/device-tree -maxdepth 6 -name "mi,dsi-panel-backplane-technology" 2>/dev/null); do
        bp_val="$(tr -d '\0\r\n' < "$bp_file" 2>/dev/null)"
        case "$bp_val" in
            *LTPS*|*ltps*) return 1 ;;
            *LTPO*|*ltpo*) return 0 ;;
        esac
    done

    # 2. 新款 LTPO 机型原生属性
    if [ "$(aod_get_prop ro.vendor.mi_sf.ltpo.support)" = "true" ]; then
        return 0
    fi

    # 3. 兼容未写 ltpo.support 属性的旧款 LTPO 机型（如 nuwa：存在 ltpo.sync.tp 或设备树 ddic-min-framerate）
    if [ "$(aod_get_prop ro.vendor.mi_sf.ltps.support)" != "true" ]; then
        if [ -n "$(aod_get_prop ro.vendor.display.ltpo.sync.tp)" ]; then
            return 0
        fi
        if [ -n "$(find /proc/device-tree -maxdepth 6 -name "mi,mdss-dsi-ddic-min-framerate" 2>/dev/null | head -n 1)" ]; then
            return 0
        fi
    fi

    return 1
}

aod_check_basic_support() {
    local xml_path="$1"
    if [ ! -f "$xml_path" ] || [ ! -s "$xml_path" ]; then
        printf '未找到有效的 device_features 配置文件'
        return 1
    fi
    if ! grep -q '</features>' "$xml_path" 2>/dev/null; then
        printf 'device_features XML 缺少 </features> 节点'
        return 1
    fi
    if ! grep -qE '<bool[[:space:]]+name="support_aod"[[:space:]]*>[[:space:]]*true[[:space:]]*</bool>' "$xml_path" 2>/dev/null; then
        printf '当前机型原生不支持基础息屏显示 (support_aod != true)'
        return 1
    fi
    return 0
}

aod_patch_xml() {
    local src_xml="$1"
    local dst_xml="$2"
    local is_fold="$3"
    local tmp_xml="${dst_xml}.tmp"

    mkdir -p "$(dirname "$dst_xml")" || return 1

    if command -v awk >/dev/null 2>&1; then
        awk -v fold="$is_fold" -v marker="$AOD_MARKER" '
            index($0, marker) > 0 { next }
            /<bool[[:space:]]+name="support_aod_fullscreen"[[:space:]]*>/ { next }
            fold == "1" && /<bool[[:space:]]+name="inner_screen_support_aod_fullscreen"[[:space:]]*>/ { next }
            /<\/features>/ {
                print "    " marker
                print "    <bool name=\"support_aod_fullscreen\">true</bool>"
                if (fold == "1") {
                    print "    <bool name=\"inner_screen_support_aod_fullscreen\">true</bool>"
                }
            }
            { print }
        ' "$src_xml" > "$tmp_xml" || { rm -f "$tmp_xml"; return 1; }
    else
        sed \
            -e "/hyperos-aod-helper/d" \
            -e '/<bool[[:space:]]*name="support_aod_fullscreen"/d' \
            "$src_xml" > "${tmp_xml}.1" || { rm -f "${tmp_xml}.1"; return 1; }
        if [ "$is_fold" = "1" ]; then
            sed -e '/<bool[[:space:]]*name="inner_screen_support_aod_fullscreen"/d' "${tmp_xml}.1" > "${tmp_xml}.2" || { rm -f "${tmp_xml}.1" "${tmp_xml}.2"; return 1; }
            mv "${tmp_xml}.2" "${tmp_xml}.1"
            sed 's|</features>|    <!-- hyperos-aod-helper -->\n    <bool name="support_aod_fullscreen">true</bool>\n    <bool name="inner_screen_support_aod_fullscreen">true</bool>\n</features>|' "${tmp_xml}.1" > "$tmp_xml" || { rm -f "${tmp_xml}.1" "$tmp_xml"; return 1; }
        else
            sed 's|</features>|    <!-- hyperos-aod-helper -->\n    <bool name="support_aod_fullscreen">true</bool>\n</features>|' "${tmp_xml}.1" > "$tmp_xml" || { rm -f "${tmp_xml}.1" "$tmp_xml"; return 1; }
        fi
        rm -f "${tmp_xml}.1"
    fi

    if [ ! -s "$tmp_xml" ]; then
        rm -f "$tmp_xml"
        return 1
    fi
    if ! grep -q '<bool name="support_aod_fullscreen">true</bool>' "$tmp_xml" 2>/dev/null; then
        rm -f "$tmp_xml"
        return 1
    fi
    if ! grep -q '</features>' "$tmp_xml" 2>/dev/null; then
        rm -f "$tmp_xml"
        return 1
    fi
    if ! grep -q '<features' "$tmp_xml" 2>/dev/null; then
        rm -f "$tmp_xml"
        return 1
    fi

    mv -f "$tmp_xml" "$dst_xml" || { rm -f "$tmp_xml"; return 1; }
    chmod 0644 "$dst_xml" 2>/dev/null
    chcon u:object_r:system_file:s0 "$dst_xml" 2>/dev/null || true
    return 0
}

aod_find_systemui_apk() {
    local apk
    for apk in \
        /system_ext/priv-app/MiuiSystemUI/MiuiSystemUI.apk \
        /product/priv-app/MiuiSystemUI/MiuiSystemUI.apk \
        /system/priv-app/MiuiSystemUI/MiuiSystemUI.apk; do
        [ -f "$apk" ] && { printf '%s' "$apk"; return 0; }
    done
    return 1
}

aod_should_enable_rro() {
    local moddir="$1"
    if [ -f "$moddir/.force_rro" ]; then
        return 0
    fi

    local level
    level="$(aod_get_prop persist.sys.computilityV2.devicelevel)"
    case "$level" in
        ''|*[!0-9]*)
            return 1
            ;;
    esac
    if [ "$level" -ge 4 ]; then
        return 1
    fi

    local sysui_apk
    sysui_apk="$(aod_find_systemui_apk)" || return 1
    if grep -qF "config_support_aod_feature_for_device" "$sysui_apk" 2>/dev/null; then
        return 0
    fi
    return 1
}

aod_set_description() {
    local moddir="$1"
    local desc="$2"
    local prop="$moddir/module.prop"
    [ -f "$prop" ] || return 0

    local safe_desc
    safe_desc="$(printf '%s' "$desc" | tr '\r\n' '  ')"
    local tmp="${prop}.tmp"
    if awk -v d="$safe_desc" '
        BEGIN { done=0 }
        /^description=/ { print "description=" d; done=1; next }
        { print }
        END { if (!done) print "description=" d }
    ' "$prop" > "$tmp" 2>/dev/null && [ -s "$tmp" ]; then
        mv -f "$tmp" "$prop"
        chmod 0644 "$prop" 2>/dev/null
    else
        rm -f "$tmp" 2>/dev/null
    fi
}

aod_fix_dir_perms() {
    local moddir="$1"
    local d
    for d in system product system_ext vendor odm mi_ext .payload; do
        if [ -d "$moddir/$d" ] && [ ! -L "$moddir/$d" ]; then
            find "$moddir/$d" -type d -exec chmod 0755 {} \; 2>/dev/null
            find "$moddir/$d" -type f -exec chmod 0644 {} \; 2>/dev/null
            chcon -R u:object_r:system_file:s0 "$moddir/$d" 2>/dev/null || true
        fi
    done

    # 传感器 JSON 位于 /odm 或 /vendor，必须使用 vendor_configs_file 上下文以便 vendor.sensors 读取
    local nonui_f
    for nonui_f in \
        "$moddir/odm/etc/sensors/config/oem_nonui.json" \
        "$moddir/system/odm/etc/sensors/config/oem_nonui.json" \
        "$moddir/.payload/odm/etc/sensors/config/oem_nonui.json" \
        "$moddir/vendor/etc/sensors/config/oem_nonui.json" \
        "$moddir/system/vendor/etc/sensors/config/oem_nonui.json" \
        "$moddir/.payload/vendor/etc/sensors/config/oem_nonui.json"; do
        if [ -f "$nonui_f" ]; then
            chmod 0644 "$nonui_f" 2>/dev/null
            chcon u:object_r:vendor_configs_file:s0 "$nonui_f" 2>/dev/null || true
        fi
    done
}

# ---- 高通 QSH 屏下红外防误触配置 (oem_nonui.json) 辅助函数 ----

aod_find_nonui_json() {
    local cand
    for cand in \
        /odm/etc/sensors/config/oem_nonui.json \
        /vendor/etc/sensors/config/oem_nonui.json; do
        if [ -f "$cand" ] && grep -q '"use_prox"' "$cand" 2>/dev/null; then
            printf '%s' "$cand"
            return 0
        fi
    done
    return 1
}

# 判断指定 oem_nonui.json 中 use_prox 的 data 是否已为 0
aod_nonui_is_disabled() {
    local file="$1"
    [ -f "$file" ] || return 1
    awk '
        BEGIN { in_blk=0; found=0 }
        /"use_prox"[[:space:]]*:/ { in_blk=1 }
        in_blk {
            if ($0 ~ /"data"[[:space:]]*:[[:space:]]*"0"/) { found=1; exit 0 }
            if ($0 ~ /\}/) { in_blk=0 }
        }
        END { exit(found ? 0 : 1) }
    ' "$file" 2>/dev/null
}

# 判断 QSH persist 缓存中 use_prox 是否已生效为 data="0"
aod_nonui_persist_is_disabled() {
    [ -f "$AOD_NONUI_PERSIST" ] || return 1
    grep -qE '"use_prox"[[:space:]]*:[[:space:]]*\{[^}]*"data"[[:space:]]*:[[:space:]]*"0"' "$AOD_NONUI_PERSIST" 2>/dev/null
}

# 首次启用隐藏小白点前备份原厂 QSH persist 缓存（绝不覆盖已有的原厂备份）
aod_backup_nonui_persist() {
    local moddir="$1"
    local bak="$moddir/.state/oem_nonui.feature.bak"
    [ -f "$bak" ] && return 0
    if [ -f "$AOD_NONUI_PERSIST" ] && ! aod_nonui_persist_is_disabled; then
        mkdir -p "$moddir/.state" 2>/dev/null
        cp -f "$AOD_NONUI_PERSIST" "$bak" 2>/dev/null
        aod_log "已备份原厂 QSH 传感器缓存: $bak"
    fi
}

# 还原原厂 QSH persist 缓存（切换回原厂、触发防砖保护或卸载模块时调用）
aod_restore_nonui_persist() {
    local moddir="$1"
    local bak="$moddir/.state/oem_nonui.feature.bak"

    # 若使用 NoMount，同步尝试移除可能残留的运行态规则
    if [ -x "/data/adb/modules/nomount/bin/nm" ]; then
        /data/adb/modules/nomount/bin/nm rule del /odm/etc/sensors/config/oem_nonui.json >/dev/null 2>&1 || true
        /data/adb/modules/nomount/bin/nm rule del /vendor/etc/sensors/config/oem_nonui.json >/dev/null 2>&1 || true
    fi

    if [ -f "$bak" ] && [ -s "$bak" ]; then
        if [ -d "$(dirname "$AOD_NONUI_PERSIST")" ]; then
            cp -f "$bak" "$AOD_NONUI_PERSIST" 2>/dev/null
            chown system:system "$AOD_NONUI_PERSIST" 2>/dev/null || true
            chmod 0600 "$AOD_NONUI_PERSIST" 2>/dev/null || true
            chcon u:object_r:vendor_persist_sensors_file:s0 "$AOD_NONUI_PERSIST" 2>/dev/null || true
            aod_log "已从备份还原原厂 QSH 传感器缓存"
        fi
    elif aod_nonui_persist_is_disabled; then
        # 无备份文件时删除被模块改写过的缓存，下次开机 QSH 将自动从原厂 /odm 重建
        rm -f "$AOD_NONUI_PERSIST" 2>/dev/null
        aod_log "已清除 QSH 传感器缓存，下次开机将自动从原厂配置重建"
    fi
}

# 动态修补 oem_nonui.json：将 use_prox.data 设为 "0"，若未修补过则将 ver 递增 1 触发 QSH 热重载
aod_patch_nonui_json() {
    local src_json="$1"
    local dst_json="$2"
    local bump_ver="${3:-1}"
    local tmp_json="${dst_json}.tmp"

    mkdir -p "$(dirname "$dst_json")" || return 1

    awk -v bump="$bump_ver" '
        BEGIN { in_blk=0; ok=0 }
        /"use_prox"[[:space:]]*:/ { in_blk=1 }
        in_blk {
            if (bump == "1" && match($0, /"ver"[[:space:]]*:[[:space:]]*"[0-9]+"/)) {
                seg = substr($0, RSTART, RLENGTH)
                val = seg
                sub(/^.*"ver"[[:space:]]*:[[:space:]]*"/, "", val)
                sub(/"$/, "", val)
                new_ver = val + 1
                sub(/"[0-9]+"$/, "\"" new_ver "\"", seg)
                $0 = substr($0, 1, RSTART - 1) seg substr($0, RSTART + RLENGTH)
            }
            if (match($0, /"data"[[:space:]]*:[[:space:]]*"[^"]*"/)) {
                seg = substr($0, RSTART, RLENGTH)
                sub(/"[^"]*"$/, "\"0\"", seg)
                $0 = substr($0, 1, RSTART - 1) seg substr($0, RSTART + RLENGTH)
                ok = 1
            }
            if ($0 ~ /\}/) { in_blk=0 }
        }
        { print }
        END { exit(ok ? 0 : 1) }
    ' "$src_json" > "$tmp_json" 2>/dev/null

    if [ $? -ne 0 ] || [ ! -s "$tmp_json" ] || ! aod_nonui_is_disabled "$tmp_json"; then
        rm -f "$tmp_json" 2>/dev/null
        return 1
    fi

    mv -f "$tmp_json" "$dst_json" || { rm -f "$tmp_json"; return 1; }
    chmod 0644 "$dst_json" 2>/dev/null
    chcon u:object_r:vendor_configs_file:s0 "$dst_json" 2>/dev/null || true
    return 0
}

# 判断当前策略下 oem_nonui.json 是否需要通过 post-fs-data bind mount 兜底
# (self_mount 模式，或 Magisk 模式下目标位于 /odm 且系统不存在 /system/odm 软链)
aod_nonui_needs_bind_mount() {
    local src_nonui="$1"
    local strategy="$2"
    if [ "$strategy" = "self_mount" ]; then
        return 0
    fi
    case "$src_nonui" in
        /odm/*)
            if [ "$strategy" = "magisk" ] && [ ! -L "/system/odm" ]; then
                return 0
            fi
            ;;
    esac
    return 1
}

# 绑定挂载单文件 oem_nonui.json（在 early-boot 的 vendor.sensors 启动前执行）
aod_bind_mount_nonui() {
    local moddir="$1"
    local state_dir="$moddir/.state"
    local hide_dots src_nonui payload_nonui err_msg

    hide_dots="$(cat "$state_dir/hide_prox_dots" 2>/dev/null)"
    [ "$hide_dots" = "1" ] || return 0
    src_nonui="$(cat "$state_dir/src_nonui" 2>/dev/null)"
    [ -n "$src_nonui" ] && [ -f "$src_nonui" ] || return 0
    payload_nonui="$moddir/.payload$src_nonui"
    [ -f "$payload_nonui" ] || return 0

    if aod_nonui_is_disabled "$src_nonui"; then
        aod_log "目标 $src_nonui 已处于 use_prox=0，跳过重复 bind 挂载"
        return 0
    fi

    chmod 0644 "$payload_nonui" 2>/dev/null
    chcon u:object_r:vendor_configs_file:s0 "$payload_nonui" 2>/dev/null || true
    err_msg="$(mount -o bind "$payload_nonui" "$src_nonui" 2>&1)"
    if [ $? -ne 0 ] && command -v busybox >/dev/null 2>&1; then
        err_msg="$(busybox mount -o bind "$payload_nonui" "$src_nonui" 2>&1)"
    fi
    if aod_nonui_is_disabled "$src_nonui"; then
        mount -o remount,ro,bind "$src_nonui" 2>/dev/null || true
        aod_log "oem_nonui.json 挂载成功 (bind): $src_nonui"
        return 0
    else
        aod_log "oem_nonui.json 挂载失败 (bind): $src_nonui -> ${err_msg:-unknown error}"
        return 1
    fi
}

# 安装期音量键选择器：wait_sec=0 表示一直等待按键；返回 0=音量+(原厂默认), 1=音量-(隐藏小白点), 2=无法读取/超时
aod_wait_volume_key() {
    local wait_sec="${1:-0}"
    local state_dir="$2"
    local res_file="$state_dir/.volkey_res"
    local pid_file="$state_dir/.volkey_pids"
    rm -f "$res_file" "$pid_file" 2>/dev/null

    command -v getevent >/dev/null 2>&1 || return 2

    # 稍等 1 秒，避开点击「刷入」瞬间的触屏/按键残留事件
    sleep 1

    local devs
    devs="$(getevent -p 2>/dev/null | awk '
        /^add device [0-9]+: / { dev=$4; in_key=0; next }
        /KEY \(0001\):/ { in_key=1 }
        in_key && /(^|[[:space:]])007[23]([[:space:]]|$)/ {
            if (dev != "" && !seen[dev]++) print dev
        }
        in_key && /^[[:space:]]*[A-Z]+ \([0-9a-fA-F]+\):/ && $0 !~ /KEY \(0001\):/ { in_key=0 }
    ')"

    if [ -n "$devs" ]; then
        local wpids="" dev idx=0
        for dev in $devs; do
            idx=$((idx + 1))
            (
                local tmp_ev="$state_dir/.volkey_ev_${idx}"
                while [ ! -f "$res_file" ]; do
                    rm -f "$tmp_ev" 2>/dev/null
                    if [ "$wait_sec" -gt 0 ] && command -v timeout >/dev/null 2>&1; then
                        timeout "$wait_sec" getevent -lqc 1 "$dev" > "$tmp_ev" 2>/dev/null &
                    else
                        getevent -lqc 1 "$dev" > "$tmp_ev" 2>/dev/null &
                    fi
                    local gpid=$!
                    echo "$gpid" >> "$pid_file"
                    wait "$gpid" 2>/dev/null
                    [ -f "$res_file" ] && break
                    local ev
                    ev="$(cat "$tmp_ev" 2>/dev/null)"
                    rm -f "$tmp_ev" 2>/dev/null
                    [ -z "$ev" ] && break
                    case "$ev" in
                        *KEY_VOLUMEUP*DOWN*)
                            echo "UP" > "$res_file"
                            break
                            ;;
                        *KEY_VOLUMEDOWN*DOWN*)
                            echo "DOWN" > "$res_file"
                            break
                            ;;
                    esac
                done
                rm -f "$tmp_ev" 2>/dev/null
            ) &
            wpids="$wpids $!"
        done

        local step_sleep="0.2"
        local max_ticks=$((wait_sec * 5))
        if ! sleep 0.1 2>/dev/null; then
            step_sleep="1"
            max_ticks="$wait_sec"
        fi

        local tick=0
        while [ ! -f "$res_file" ]; do
            if [ "$wait_sec" -gt 0 ] && [ "$tick" -ge "$max_ticks" ]; then
                break
            fi
            sleep "$step_sleep"
            tick=$((tick + 1))
        done

        if [ -f "$pid_file" ]; then
            local gp
            while read -r gp; do
                [ -n "$gp" ] && kill "$gp" 2>/dev/null
            done < "$pid_file"
        fi
        local wp
        for wp in $wpids; do
            kill "$wp" 2>/dev/null
        done
        wait $wpids 2>/dev/null
        rm -f "$pid_file" "$state_dir"/.volkey_ev_* 2>/dev/null
    else
        local now_ts end_ts rem line
        now_ts="$(date +%s 2>/dev/null)"
        case "$now_ts" in ''|*[!0-9]*) now_ts=0 ;; esac
        end_ts=$((now_ts + wait_sec))
        while :; do
            if [ "$wait_sec" -gt 0 ]; then
                now_ts="$(date +%s 2>/dev/null)"
                case "$now_ts" in ''|*[!0-9]*) now_ts=$end_ts ;; esac
                rem=$((end_ts - now_ts))
                [ "$rem" -le 0 ] && break
                if command -v timeout >/dev/null 2>&1; then
                    line="$(timeout "$rem" getevent -lqc 1 2>/dev/null)"
                else
                    line="$(getevent -lqc 1 2>/dev/null)"
                fi
            else
                line="$(getevent -lqc 1 2>/dev/null)"
            fi
            [ -z "$line" ] && break
            case "$line" in
                *KEY_VOLUMEUP*DOWN*)   echo "UP" > "$res_file"; break ;;
                *KEY_VOLUMEDOWN*DOWN*) echo "DOWN" > "$res_file"; break ;;
            esac
        done
    fi

    local result=""
    [ -f "$res_file" ] && result="$(cat "$res_file" 2>/dev/null | tr -d '\r\n')"
    rm -f "$res_file" 2>/dev/null

    case "$result" in
        UP)   return 0 ;;
        DOWN) return 1 ;;
        *)    return 2 ;;
    esac
}

# 生成/同步模块挂载文件
aod_prepare_files() {
    local moddir="$1"
    local state_dir="$moddir/.state"
    mkdir -p "$state_dir" 2>/dev/null

    local dev
    dev="$(aod_get_device)"
    if [ -z "$dev" ]; then
        AOD_LAST_ERR="无法读取设备代号 (ro.product.device)"
        return 1
    fi

    local src_xml
    src_xml="$(aod_find_device_feature_xml "$dev")"
    if [ -z "$src_xml" ]; then
        AOD_LAST_ERR="未找到设备特征配置 (${dev}.xml)，非小米/HyperOS 机型？"
        return 1
    fi

    local already_patched="0"
    if grep -qF "$AOD_MARKER" "$src_xml" 2>/dev/null; then
        already_patched="1"
        aod_log "检测到 $src_xml 当前已含本模块标记 (覆盖升级或运行态挂载)，将去重重修补并在下次开机前重新校对原机哈希"
    fi

    local check_err
    check_err="$(aod_check_basic_support "$src_xml")"
    if [ $? -ne 0 ]; then
        AOD_LAST_ERR="$check_err"
        return 1
    fi

    local root_mgr meta_id meta_name strategy
    root_mgr="$(aod_detect_root_manager)"
    meta_id="$(aod_get_active_metamodule)"
    meta_name="$(aod_format_metamodule_name "$meta_id")"
    strategy="$(aod_detect_mount_strategy)"

    local xml_rel
    xml_rel="$(aod_target_rel_path "$src_xml" "$strategy")"
    if [ -z "$xml_rel" ]; then
        AOD_LAST_ERR="不支持的配置文件路径: $src_xml"
        return 1
    fi

    local is_fold="0"
    if aod_is_fold_device "$src_xml"; then
        is_fold="1"
    fi

    local use_rro="0"
    if aod_should_enable_rro "$moddir" && [ -f "$moddir/assets/$AOD_RRO_FILENAME" ]; then
        use_rro="1"
    fi

    local hide_dots="0"
    if [ -f "$state_dir/hide_prox_dots" ]; then
        hide_dots="$(cat "$state_dir/hide_prox_dots" 2>/dev/null | tr -d '\r\n')"
    fi
    [ "$hide_dots" = "1" ] || hide_dots="0"

    local src_nonui=""
    local nonui_hash=""
    local nonui_applied="0"
    if [ "$hide_dots" = "1" ]; then
        src_nonui="$(aod_find_nonui_json)"
        if [ -z "$src_nonui" ]; then
            aod_log "未找到高通 oem_nonui.json，自动关闭隐藏小白点选项"
            hide_dots="0"
        fi
    fi

    local src_hash="REBUILD_ON_BOOT"
    if [ "$already_patched" = "0" ]; then
        src_hash="$(aod_calc_hash "$src_xml")"
    fi

    aod_clear_mount_tree "$moddir"

    local dst_xml="$moddir/$xml_rel"
    if ! aod_patch_xml "$src_xml" "$dst_xml" "$is_fold"; then
        aod_clear_mount_tree "$moddir"
        AOD_LAST_ERR="修补或校验 device_features XML 失败"
        return 1
    fi

    if [ "$use_rro" = "1" ]; then
        local rro_rel
        rro_rel="$(aod_target_rel_path "/product/overlay/$AOD_RRO_FILENAME" "$strategy")"
        local dst_rro="$moddir/$rro_rel"
        mkdir -p "$(dirname "$dst_rro")"
        if ! cp -f "$moddir/assets/$AOD_RRO_FILENAME" "$dst_rro"; then
            aod_clear_mount_tree "$moddir"
            AOD_LAST_ERR="复制 RRO 兼容包失败"
            return 1
        fi
        chmod 0644 "$dst_rro" 2>/dev/null
    fi

    if [ "$hide_dots" = "1" ] && [ -n "$src_nonui" ]; then
        aod_backup_nonui_persist "$moddir"
        local nonui_already_patched="0"
        local bump_ver="1"
        if aod_nonui_is_disabled "$src_nonui"; then
            nonui_already_patched="1"
            bump_ver="0"
            nonui_hash="REBUILD_ON_BOOT"
            aod_log "检测到 $src_nonui 当前已为 use_prox=0，保持 ver 并在下次开机前重新校对原机哈希"
        else
            nonui_hash="$(aod_calc_hash "$src_nonui")"
        fi

        local nonui_rel dst_nonui
        if aod_nonui_needs_bind_mount "$src_nonui" "$strategy"; then
            nonui_rel=".payload${src_nonui}"
        else
            nonui_rel="$(aod_target_rel_path "$src_nonui" "$strategy")"
        fi
        dst_nonui="$moddir/$nonui_rel"
        if aod_patch_nonui_json "$src_nonui" "$dst_nonui" "$bump_ver"; then
            nonui_applied="1"
        else
            aod_log "警告: 修补 $src_nonui 失败，已自动降级为原厂默认传感器配置"
            hide_dots="0"
            src_nonui=""
            nonui_hash=""
        fi
    fi

    aod_fix_dir_perms "$moddir"
    aod_sync_partition_symlinks "$moddir" "$strategy"

    printf '%s\n' "$src_xml" > "$state_dir/src_xml"
    printf '%s\n' "$src_hash" > "$state_dir/orig_xml.sha256"
    printf '%s\n' "$strategy" > "$state_dir/mount_strategy"
    printf '%s\n' "$meta_id" > "$state_dir/meta_id"
    printf '%s\n' "$is_fold" > "$state_dir/is_fold"
    printf '%s\n' "$use_rro" > "$state_dir/use_rro"
    printf '%s\n' "$hide_dots" > "$state_dir/hide_prox_dots"
    printf '%s\n' "$src_nonui" > "$state_dir/src_nonui"
    printf '%s\n' "$nonui_hash" > "$state_dir/orig_nonui.sha256"
    printf '%s\n' "$dev" > "$state_dir/device"

    AOD_RESULT_DEV="$dev"
    AOD_RESULT_XML="$src_xml"
    AOD_RESULT_ROOT="$root_mgr"
    AOD_RESULT_META_ID="$meta_id"
    AOD_RESULT_META="$meta_name"
    AOD_RESULT_STRATEGY="$strategy"
    AOD_RESULT_STRATEGY_DESC="$(aod_format_strategy_desc "$strategy" "$meta_name")"
    AOD_RESULT_FOLD="$is_fold"
    AOD_RESULT_RRO="$use_rro"
    AOD_RESULT_HIDE_DOTS="$nonui_applied"
    AOD_RESULT_NONUI="$src_nonui"

    aod_log "准备完成: dev=$dev root=$root_mgr meta=$meta_name($meta_id) strategy=$strategy xml=$src_xml fold=$is_fold rro=$use_rro hide_dots=$nonui_applied"
    return 0
}

# 模块自挂载兜底执行（仅在无元模块的 self_mount 策略下调用）
aod_do_self_mount() {
    local moddir="$1"
    local state_dir="$moddir/.state"
    local src_xml payload_xml use_rro rro_dir err_msg

    src_xml="$(cat "$state_dir/src_xml" 2>/dev/null)"
    [ -n "$src_xml" ] || { aod_log "自挂载失败: src_xml 记录为空"; return 1; }
    payload_xml="$moddir/.payload$src_xml"
    [ -f "$payload_xml" ] || { aod_log "自挂载失败: 找不到 $payload_xml"; return 1; }

    # 1. 单文件 bind mount 覆盖 device_features XML（优先 -o bind，兼容 toybox 与 busybox）
    if ! grep -qF "$AOD_MARKER" "$src_xml" 2>/dev/null; then
        aod_update_boot_stage "$state_dir" "mount_xml"
        chmod 0644 "$payload_xml" 2>/dev/null
        chcon u:object_r:system_file:s0 "$payload_xml" 2>/dev/null || true
        err_msg="$(mount -o bind "$payload_xml" "$src_xml" 2>&1)"
        if [ $? -ne 0 ] && command -v busybox >/dev/null 2>&1; then
            err_msg="$(busybox mount -o bind "$payload_xml" "$src_xml" 2>&1)"
        fi
        if grep -qF "$AOD_MARKER" "$src_xml" 2>/dev/null; then
            mount -o remount,ro,bind "$src_xml" 2>/dev/null || true
            aod_log "自挂载成功 (bind): $src_xml"
        else
            aod_log "自挂载失败 (bind): $src_xml -> ${err_msg:-unknown error}"
            return 1
        fi
    else
        aod_log "目标 XML 已包含本模块标记，跳过重复自挂载"
    fi

    # 2. 若启用了低算力 RRO 包，先检查 /product/overlay 是否已被小米 mi_ext 叠挂为 OverlayFS
    use_rro="$(cat "$state_dir/use_rro" 2>/dev/null)"
    rro_dir="$moddir/.payload/product/overlay"
    if [ "$use_rro" = "1" ] && [ -f "$rro_dir/$AOD_RRO_FILENAME" ]; then
        if [ ! -f "/product/overlay/$AOD_RRO_FILENAME" ]; then
            if aod_is_overlay_mount "/product/overlay"; then
                aod_log "警告: 检测到 /product/overlay 已被系统 mi_ext 叠挂为 OverlayFS，为避免嵌套叠挂引发卡第一屏风险，自挂载模式已跳过 RRO 挂载（建议安装 Magic Mount 或 NoMount 等元模块）"
            else
                aod_update_boot_stage "$state_dir" "mount_rro"
                chmod 0644 "$rro_dir/$AOD_RRO_FILENAME" 2>/dev/null
                chcon -R u:object_r:system_file:s0 "$rro_dir" 2>/dev/null || true
                err_msg="$(mount -t overlay overlay -o "ro,lowerdir=${rro_dir}:/product/overlay" /product/overlay 2>&1)"
                if [ $? -ne 0 ] && command -v busybox >/dev/null 2>&1; then
                    err_msg="$(busybox mount -t overlay overlay -o "ro,lowerdir=${rro_dir}:/product/overlay" /product/overlay 2>&1)"
                fi
                if [ -f "/product/overlay/$AOD_RRO_FILENAME" ]; then
                    aod_log "自挂载 RRO 成功 (overlayfs): /product/overlay/$AOD_RRO_FILENAME"
                else
                    aod_log "警告: 无元模块下 RRO 叠挂失败 (${err_msg:-unsupported})，建议安装 Magic Mount 或 NoMount 等元模块以启用低算力 RRO"
                fi
            fi
        fi
    fi
    return 0
}

# 校验目标进程自身挂载命名空间内是否能看到已注入的 XML
# 返回: 0=进程内可见且已注入, 1=进程内未看到注入(疑似被卸载模块拦截), 2=进程未运行或无法读取
aod_verify_proc_xml_active() {
    local moddir="$1"
    local pkg="$2"
    local src_xml pid

    src_xml="$(cat "$moddir/.state/src_xml" 2>/dev/null)"
    if [ -z "$src_xml" ]; then
        local dev
        dev="$(aod_get_device)"
        src_xml="$(aod_find_device_feature_xml "$dev")"
    fi
    [ -n "$src_xml" ] || return 2

    pid="$(pidof "$pkg" 2>/dev/null | awk '{print $1}')"
    [ -n "$pid" ] || return 2

    if command -v nsenter >/dev/null 2>&1; then
        if ! nsenter -t "$pid" -m -- /system/bin/sh -c '[ -f "$1" ]' _ "$src_xml" 2>/dev/null; then
            return 2
        fi
        if nsenter -t "$pid" -m -- grep -qF "$AOD_MARKER" "$src_xml" 2>/dev/null && \
           nsenter -t "$pid" -m -- grep -q '<bool name="support_aod_fullscreen">true</bool>' "$src_xml" 2>/dev/null; then
            return 0
        fi
        return 1
    fi

    local pfile="/proc/${pid}/root${src_xml}"
    [ -f "$pfile" ] || return 2
    if grep -qF "$AOD_MARKER" "$pfile" 2>/dev/null && \
       grep -q '<bool name="support_aod_fullscreen">true</bool>' "$pfile" 2>/dev/null; then
        return 0
    fi
    return 1
}

# 校验运行态 XML 是否已真正生效（先核验 Root 视角，再核验 SystemUI 进程视角）
aod_verify_mounted_active() {
    local moddir="$1"
    local src_xml
    src_xml="$(cat "$moddir/.state/src_xml" 2>/dev/null)"
    if [ -z "$src_xml" ]; then
        local dev
        dev="$(aod_get_device)"
        src_xml="$(aod_find_device_feature_xml "$dev")"
    fi
    [ -f "$src_xml" ] || return 1
    if ! grep -qF "$AOD_MARKER" "$src_xml" 2>/dev/null || \
       ! grep -q '<bool name="support_aod_fullscreen">true</bool>' "$src_xml" 2>/dev/null; then
        return 1
    fi

    # 若 com.android.systemui 已运行，进一步确认未被 KSU/Zygisk 卸载模块拦截
    aod_verify_proc_xml_active "$moddir" "com.android.systemui"
    if [ $? -eq 1 ]; then
        return 1
    fi
    return 0
}

aod_format_active_desc() {
    local moddir="$1"
    if [ -n "$moddir" ] && ! aod_verify_mounted_active "$moddir"; then
        printf '%s' "$AOD_UNMOUNTED_DESC"
    else
        printf '%s' "$AOD_BASE_DESC"
    fi
}

# 开机后只读预热 MIUIAod 插件 APK/VDEX/ODEX 到内核 Page Cache，减轻首次锁屏冷读盘开销
aod_prewarm_page_cache() {
    (
        local f
        for f in \
            /product/priv-app/MIUIAod/MIUIAod.apk \
            /product/priv-app/MIUIAod/oat/arm64/MIUIAod.odex \
            /product/priv-app/MIUIAod/oat/arm64/MIUIAod.vdex \
            /system_ext/priv-app/MIUIAod/MIUIAod.apk \
            /system_ext/priv-app/MIUIAod/oat/arm64/MIUIAod.odex \
            /system_ext/priv-app/MIUIAod/oat/arm64/MIUIAod.vdex; do
            [ -f "$f" ] && cat "$f" > /dev/null 2>&1
        done
    ) >/dev/null 2>&1 &
}
