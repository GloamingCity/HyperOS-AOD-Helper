#!/system/bin/sh
# HyperOS AOD Helper - Shared helper functions
# Author: GloamingCity

AOD_MARKER="<!-- hyperos-aod-helper -->"
AOD_RRO_FILENAME="FullAodCompatOverlay.apk"
AOD_BASE_DESC="✅ 为小米 / Redmi HyperOS LTPS 机型原生解锁全天候全屏息屏显示（兼容高通/天玑、直板/折叠屏、Magisk/KSU/APatch 与各类元模块）。"
AOD_FAILSAFE_DESC="❌ 已触发防砖保护并自动禁用。"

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

aod_get_metamodule_name() {
    if [ -L "/data/adb/metamodule" ]; then
        basename "$(readlink -f /data/adb/metamodule 2>/dev/null)" 2>/dev/null
    else
        printf 'none'
    fi
}

aod_get_metamodule_display_name() {
    local meta
    meta="$(aod_get_metamodule_name)"
    case "$meta" in
        nomount) printf 'NoMount' ;;
        *) printf '%s' "$meta" ;;
    esac
}

aod_detect_layout_mode() {
    # NoMount 按模块根目录独立分区加载 (e.g. $MODDIR/product/...)
    # Magisk 及基于 OverlayFS 的元模块 (meta-overlayfs, mountify, hybrid_mount) 按 $MODDIR/system/product/... 加载
    if [ "$(aod_get_metamodule_name)" = "nomount" ]; then
        printf 'root_partition'
    else
        printf 'system_mirror'
    fi
}

aod_target_rel_path() {
    local real_path="$1"
    local mode="$2"
    case "$real_path" in
        /system/*)
            printf '%s' "${real_path#/}"
            ;;
        /product/*|/system_ext/*|/vendor/*|/odm/*|/mi_ext/*)
            if [ "$mode" = "root_partition" ]; then
                printf '%s' "${real_path#/}"
            else
                printf 'system%s' "$real_path"
            fi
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
        "$moddir/mi_ext" 2>/dev/null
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
        # 无 awk 时的纯 sed 兜底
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

    # 严格完整性校验，绝不放行损坏的 XML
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
    # 允许通过 .force_rro 调试验证 RRO 加载
    if [ -f "$moddir/.force_rro" ]; then
        return 0
    fi

    local level
    level="$(aod_get_prop persist.sys.computilityV2.devicelevel)"
    # 仅在算力等级存在、为纯数字且 < 4 时考虑启用 RRO
    case "$level" in
        ''|*[!0-9]*)
            return 1
            ;;
    esac
    if [ "$level" -ge 4 ]; then
        return 1
    fi

    # 进一步确认当前 SystemUI 确实包含 config_support_aod_feature_for_device 资源
    # Android 11+ 强制 resources.arsc 未压缩 (Stored)，可直接固定串匹配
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
    for d in system product system_ext vendor odm mi_ext; do
        if [ -d "$moddir/$d" ]; then
            find "$moddir/$d" -type d -exec chmod 0755 {} \; 2>/dev/null
            find "$moddir/$d" -type f -exec chmod 0644 {} \; 2>/dev/null
            chcon -R u:object_r:system_file:s0 "$moddir/$d" 2>/dev/null || true
        fi
    done
}

# 生成/同步模块挂载文件
# 参数: moddir
# 返回: 0=成功, 1=不兼容或生成失败 (错误信息写入 AOD_LAST_ERR)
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

    local layout_mode
    layout_mode="$(aod_detect_layout_mode)"
    local xml_rel
    xml_rel="$(aod_target_rel_path "$src_xml" "$layout_mode")"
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
        rro_rel="$(aod_target_rel_path "/product/overlay/$AOD_RRO_FILENAME" "$layout_mode")"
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

    printf '%s\n' "$src_xml" > "$state_dir/src_xml"
    printf '%s\n' "$src_hash" > "$state_dir/orig_xml.sha256"
    printf '%s\n' "$layout_mode" > "$state_dir/layout_mode"
    printf '%s\n' "$is_fold" > "$state_dir/is_fold"
    printf '%s\n' "$use_rro" > "$state_dir/use_rro"
    printf '%s\n' "$dev" > "$state_dir/device"

    AOD_RESULT_DEV="$dev"
    AOD_RESULT_XML="$src_xml"
    AOD_RESULT_LAYOUT="$layout_mode"
    AOD_RESULT_META="$(aod_get_metamodule_display_name)"
    AOD_RESULT_FOLD="$is_fold"
    AOD_RESULT_RRO="$use_rro"

    aod_log "准备完成: dev=$dev xml=$src_xml layout=$layout_mode meta=$AOD_RESULT_META fold=$is_fold rro=$use_rro hash=$src_hash"
    return 0
}

aod_format_active_desc() {
    printf '%s' "$AOD_BASE_DESC"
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
