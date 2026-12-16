#!/system/bin/sh
# HyperOS AOD Helper - Shared helper functions
# Author: GloamingCity

AOD_MARKER="<!-- hyperos-aod-helper -->"
AOD_RRO_FILENAME="FullAodCompatOverlay.apk"
AOD_RRO_PKG="io.github.hyperos.aod.helper"
AOD_BASE_DESC="✅ 为小米 / REDMI LTPS 机型解锁全屏AOD。"
AOD_FAILSAFE_DESC="❌ 已触发防砖保护并自动禁用。"
AOD_UNMOUNTED_DESC="⚠️ 模块已启用但配置未生效，请点击「执行」查看诊断。"

aod_log() {
    local ts
    ts="$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null)"
    [ -n "$AOD_LOG_FILE" ] && printf '[%s] %s\n' "$ts" "$1" >> "$AOD_LOG_FILE" 2>/dev/null
}

aod_get_prop() {
    getprop "$1" 2>/dev/null | tr -d '\r\n'
}

aod_get_device() {
    local dev
    for key in ro.product.device ro.product.vendor.device ro.product.odm.device ro.product.system.device; do
        dev="$(aod_get_prop "$key")"
        [ -n "$dev" ] && { printf '%s' "$dev"; return 0; }
    done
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
# (与 meta-hybrid_mount / meta-magic_mount-rs 的 metainstall.sh 规范保持完全一致)
aod_sync_partition_symlinks() {
    local moddir="$1"
    local strategy="$2"
    [ "$strategy" = "meta_system_link" ] || return 0

    local part
    for part in product system_ext vendor odm mi_ext; do
        if [ -d "$moddir/system/$part" ] && [ -d "/$part" ] && [ -L "/system/$part" ]; then
            if [ ! -e "$moddir/$part" ] && [ ! -L "$moddir/$part" ]; then
                ln -sf "./system/$part" "$moddir/$part" 2>/dev/null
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

    aod_fix_dir_perms "$moddir"
    aod_sync_partition_symlinks "$moddir" "$strategy"

    printf '%s\n' "$src_xml" > "$state_dir/src_xml"
    printf '%s\n' "$src_hash" > "$state_dir/orig_xml.sha256"
    printf '%s\n' "$strategy" > "$state_dir/mount_strategy"
    printf '%s\n' "$meta_id" > "$state_dir/meta_id"
    printf '%s\n' "$is_fold" > "$state_dir/is_fold"
    printf '%s\n' "$use_rro" > "$state_dir/use_rro"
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

    aod_log "准备完成: dev=$dev root=$root_mgr meta=$meta_name($meta_id) strategy=$strategy xml=$src_xml fold=$is_fold rro=$use_rro"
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

    # 2. 若启用了低算力 RRO 包，尝试通过只读 OverlayFS 叠加 /product/overlay
    use_rro="$(cat "$state_dir/use_rro" 2>/dev/null)"
    rro_dir="$moddir/.payload/product/overlay"
    if [ "$use_rro" = "1" ] && [ -f "$rro_dir/$AOD_RRO_FILENAME" ]; then
        if [ ! -f "/product/overlay/$AOD_RRO_FILENAME" ]; then
            chmod 0644 "$rro_dir/$AOD_RRO_FILENAME" 2>/dev/null
            chcon -R u:object_r:system_file:s0 "$rro_dir" 2>/dev/null || true
            err_msg="$(mount -t overlay overlay -o "ro,lowerdir=${rro_dir}:/product/overlay" /product/overlay 2>&1)"
            if [ $? -ne 0 ] && command -v busybox >/dev/null 2>&1; then
                err_msg="$(busybox mount -t overlay overlay -o "ro,lowerdir=${rro_dir}:/product/overlay" /product/overlay 2>&1)"
            fi
            if [ -f "/product/overlay/$AOD_RRO_FILENAME" ]; then
                aod_log "自挂载 RRO 成功 (overlayfs): /product/overlay/$AOD_RRO_FILENAME"
            else
                aod_log "警告: 无元模块下 RRO 叠挂失败 (${err_msg:-unsupported})，建议安装 NoMount 等元模块以启用低算力 RRO"
            fi
        fi
    fi
    return 0
}

# 校验运行态 XML 是否已真正生效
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
    grep -qF "$AOD_MARKER" "$src_xml" 2>/dev/null && grep -q '<bool name="support_aod_fullscreen">true</bool>' "$src_xml" 2>/dev/null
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
