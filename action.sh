#!/system/bin/sh
# HyperOS AOD Helper - One-click diagnostics action (Magisk / KernelSU / APatch)
# 点击模块列表中的「执行 / 操作」按钮即可输出一屏诊断报告，方便截图反馈

MODDIR="${0%/*}"
. "$MODDIR/common.sh"

STATE_DIR="$MODDIR/.state"
VER="$(awk -F= '/^version=/{print $2; exit}' "$MODDIR/module.prop" 2>/dev/null | tr -d '\r\n')"
NOW="$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null)"

DEV="$(aod_get_device)"
MOD_DEV="$(aod_get_prop ro.product.mod_device)"
MODEL="$(aod_get_prop ro.product.marketname)"
[ -z "$MODEL" ] && MODEL="$(aod_get_prop ro.product.model)"
HW="$(aod_get_prop ro.hardware)"
SOC="$(aod_get_prop ro.soc.model)"
[ -z "$SOC" ] && SOC="$(aod_get_prop ro.board.platform)"
OS_VER="$(aod_get_prop ro.build.version.incremental)"
AND_VER="$(aod_get_prop ro.build.version.release)"
SDK_VER="$(aod_get_prop ro.build.version.sdk)"
COMP_V2="$(aod_get_prop persist.sys.computilityV2.devicelevel)"
[ -z "$COMP_V2" ] && COMP_V2="未定义"

ROOT_MGR="$(aod_detect_root_manager)"
META_ID="$(aod_get_active_metamodule)"
META_NAME="$(aod_format_metamodule_name "$META_ID")"
META_STAT="$(aod_get_metamodule_status)"
CUR_STRATEGY="$(cat "$STATE_DIR/mount_strategy" 2>/dev/null)"
[ -z "$CUR_STRATEGY" ] && CUR_STRATEGY="$(aod_detect_mount_strategy)"
STRATEGY_DESC="$(aod_format_strategy_desc "$CUR_STRATEGY" "$META_NAME")"

SRC_XML="$(cat "$STATE_DIR/src_xml" 2>/dev/null)"
[ -z "$SRC_XML" ] && SRC_XML="$(aod_find_device_feature_xml "$DEV")"

# 获取系统组件版本与代码特征（判断 ROM 是否原生包含全屏AOD代码）
get_pkg_ver() {
    dumpsys package "$1" 2>/dev/null | awk -F= '/versionName=/{print $2; exit}' | tr -d '\r\n'
}
SYSUI_VER="$(get_pkg_ver com.android.systemui)"
AOD_VER="$(get_pkg_ver com.miui.aod)"

SYSUI_APK="$(aod_find_systemui_apk)"
AOD_APK=""
for cand in /product/priv-app/MIUIAod/MIUIAod.apk /system_ext/priv-app/MIUIAod/MIUIAod.apk /system/priv-app/MIUIAod/MIUIAod.apk; do
    [ -f "$cand" ] && { AOD_APK="$cand"; break; }
done

SYSUI_RRO_CAP="?"
if [ -n "$SYSUI_APK" ]; then
    if grep -qF "config_support_aod_feature_for_device" "$SYSUI_APK" 2>/dev/null; then
        SYSUI_RRO_CAP="Y"
    else
        SYSUI_RRO_CAP="N"
    fi
fi

AOD_FULL_CAP="?"
if [ -n "$AOD_APK" ] && command -v unzip >/dev/null 2>&1; then
    if unzip -p "$AOD_APK" "classes*.dex" 2>/dev/null | grep -qF "support_aod_fullscreen"; then
        AOD_FULL_CAP="Y"
    else
        AOD_FULL_CAP="N"
    fi
fi

aod_check_sf_fullscreen_support
SF_CAP_RC=$?
if [ "$SF_CAP_RC" = "0" ]; then
    SF_CAP_DESC="✅ 已内置全屏AOD (libmisurfaceflinger)"
elif [ "$SF_CAP_RC" = "1" ]; then
    if aod_is_mtk_device && aod_has_lsposed; then
        SF_CAP_DESC="⚠️ 未内置全屏AOD底层 (天玑伴侣 Hook 绕过模式)"
    else
        SF_CAP_DESC="❌ 未检测到全屏AOD底层支持"
    fi
else
    SF_CAP_DESC="ℹ️ 未定位到 libmisurfaceflinger.so"
fi

echo "========================================"
echo " HyperOS AOD Helper 诊断报告 (${VER:-unknown})"
echo " 时间: ${NOW:-unknown}"
echo "========================================"

if [ -d "/data/adb/modules_update/hyperos-aod-helper" ]; then
    echo " ⚠️ 检测到待重启更新，请先重启手机后再核验！"
    echo "----------------------------------------"
fi

echo "[1. 设备与挂载环境]"
if [ -n "$MOD_DEV" ] && [ "$MOD_DEV" != "$DEV" ]; then
    echo " 机型/代号: ${MODEL:-?} (${DEV:-?} | mod=${MOD_DEV})"
else
    echo " 机型/代号: ${MODEL:-?} (${DEV:-?})"
fi
echo " 芯片/算力: ${HW:-?} / ${SOC:-?} | computilityV2=${COMP_V2}"
echo " 系统版本 : ${OS_VER:-?} (Android ${AND_VER:-?} / API ${SDK_VER:-?})"
echo " 组件特征 : SysUI=${SYSUI_VER:-?}[rro=${SYSUI_RRO_CAP}] | Aod=${AOD_VER:-?}[full=${AOD_FULL_CAP}]"
echo " 底层支持 : ${SF_CAP_DESC}"
echo " Root/元模块: ${ROOT_MGR} | ${META_NAME} (${META_STAT})"
echo " 挂载方式 : ${STRATEGY_DESC}"

echo ""
echo "[2. 配置挂载核验]"
echo " 目标XML  : ${SRC_XML:-未找到}"
XML_DIR="$(dirname "$SRC_XML" 2>/dev/null)"
if [ -d "$XML_DIR" ]; then
    XML_LIST=""
    XML_CNT=0
    for xf in "$XML_DIR"/*.xml; do
        [ -f "$xf" ] || continue
        XML_CNT=$((XML_CNT + 1))
        XML_LIST="${XML_LIST:+$XML_LIST, }$(basename "$xf")"
    done
    if [ "$XML_CNT" -gt 1 ]; then
        echo " 目录XML  : (${XML_CNT}个) ${XML_LIST}"
    fi
fi

if [ -n "$SRC_XML" ] && [ -f "$SRC_XML" ]; then
    HAS_MARKER=0
    HAS_FULL=0
    grep -qF "$AOD_MARKER" "$SRC_XML" 2>/dev/null && HAS_MARKER=1
    grep -q '<bool name="support_aod_fullscreen">true</bool>' "$SRC_XML" 2>/dev/null && HAS_FULL=1
    if [ "$HAS_MARKER" = "1" ] && [ "$HAS_FULL" = "1" ]; then
        echo " XML生效  : ✅ 已生效 (support_aod_fullscreen=true)"
    elif [ "$HAS_FULL" = "1" ]; then
        echo " XML生效  : ℹ️ 原机已自带 support_aod_fullscreen=true"
    else
        echo " XML生效  : ❌ 未生效 (目标文件未包含模块注入!)"
    fi
else
    echo " XML生效  : ❌ 目标文件不可读或不存在"
fi

aod_verify_proc_xml_active "$MODDIR" "com.android.systemui"
SYSUI_VIS=$?
aod_verify_proc_xml_active "$MODDIR" "com.miui.miwallpaper"
WP_VIS=$?
if [ "$SYSUI_VIS" = "0" ] && [ "$WP_VIS" = "0" ]; then
    echo " 进程可见 : ✅ 系统界面 & 壁纸 均已读取模块配置"
elif [ "$SYSUI_VIS" = "1" ] || [ "$WP_VIS" = "1" ]; then
    S_TAG="正常"; [ "$SYSUI_VIS" = "1" ] && S_TAG="被卸载"; [ "$SYSUI_VIS" = "2" ] && S_TAG="未运行"
    W_TAG="正常"; [ "$WP_VIS" = "1" ] && W_TAG="被卸载"; [ "$WP_VIS" = "2" ] && W_TAG="未运行"
    echo " 进程可见 : ❌ 已被「卸载模块」拦截！(系统界面=${S_TAG} | 壁纸=${W_TAG})"
    echo " 修复建议 : 推荐使用 NoMount，或者在管理器中对 系统界面（com.android.systemui） 与 壁纸（com.miui.miwallpaper） 关闭「卸载模块」后重启"
elif [ "$SYSUI_VIS" = "0" ]; then
    echo " 进程可见 : ✅ 系统界面已读取 (壁纸进程暂未运行)"
fi

if [ "$CUR_STRATEGY" = "meta_root" ] && [ -x "/data/adb/modules/nomount/bin/nm" ]; then
    NM_CNT="$(/data/adb/modules/nomount/bin/nm list 2>/dev/null | grep -c "hyperos-aod-helper" 2>/dev/null)"
    echo " NoMount  : 已注入规则 ${NM_CNT:-0} 条"
elif [ "$CUR_STRATEGY" = "self_mount" ]; then
    if mount 2>/dev/null | grep -q "device_features"; then
        echo " 自挂载表 : ✅ 已命中 device_features 挂载点"
    else
        echo " 自挂载表 : ❌ 未在 mount 表中发现 device_features"
    fi
fi

LTPS_PROP="$(aod_get_prop ro.vendor.mi_sf.ltps.support)"
[ -z "$LTPS_PROP" ] && LTPS_PROP="(未定义/默认false)"
echo " LTPS属性 : ro.vendor.mi_sf.ltps.support=${LTPS_PROP}"

IS_FOLD="$(cat "$STATE_DIR/is_fold" 2>/dev/null)"
USE_RRO="$(cat "$STATE_DIR/use_rro" 2>/dev/null)"
if [ "$IS_FOLD" = "1" ]; then
    echo " 折叠屏   : 已启用内屏兼容"
fi
if [ "$USE_RRO" = "1" ]; then
    RRO_LINE="$(cmd overlay list com.android.systemui 2>/dev/null | grep "$AOD_RRO_PKG" | head -n 1)"
    RRO_VAL="$(cmd overlay lookup com.android.systemui com.android.systemui:bool/config_support_aod_feature_for_device 2>/dev/null | tail -n 1 | tr -d '\r\n')"
    if [ -n "$RRO_LINE" ]; then
        echo " RRO兼容包: 已启用 -> ${RRO_LINE}${RRO_VAL:+ | 查值=${RRO_VAL}}"
    elif [ "$CUR_STRATEGY" = "self_mount" ] && aod_is_overlay_mount "/product/overlay"; then
        echo " RRO兼容包: ⚠️ 自挂载已安全跳过 (因 /product/overlay 已被 mi_ext 叠挂，建议安装 Magic Mount 或 NoMount)"
    else
        echo " RRO兼容包: ⚠️ 已部署但系统未列出 ${AOD_RRO_PKG}${RRO_VAL:+ (查值=${RRO_VAL})}"
    fi
else
    echo " RRO兼容包: 未启用 (当前机型无需启用)"
fi

if aod_is_mtk_device; then
    LSP_STAT="未安装/未启用"
    aod_has_lsposed && LSP_STAT="已检测到"
    if aod_is_mtk_lsp_installed; then
        MTK_APK_VER="$(aod_get_mtk_lsp_version)"
        if aod_is_k60_ultra; then
            echo " 天玑伴侣 : ✅ 已安装 (v${MTK_APK_VER:-?} | LSPosed=${LSP_STAT} | K60U需勾系统框架+系统界面)"
        else
            echo " 天玑伴侣 : ✅ 已安装 (v${MTK_APK_VER:-?} | LSPosed=${LSP_STAT} | 需勾系统框架)"
        fi
    else
        echo " 天玑伴侣 : ⚠️ 未安装 (LSPosed=${LSP_STAT} | 请重刷本模块或手动安装 MtkAodCompanion.apk)"
    fi
fi

HIDE_DOTS="$(cat "$STATE_DIR/hide_prox_dots" 2>/dev/null | tr -d '\r\n')"
SRC_NONUI="$(cat "$STATE_DIR/src_nonui" 2>/dev/null)"
[ -z "$SRC_NONUI" ] && SRC_NONUI="$(aod_find_nonui_json)"
if [ "$HIDE_DOTS" = "1" ]; then
    if [ -n "$SRC_NONUI" ] && aod_nonui_is_disabled "$SRC_NONUI"; then
        if aod_nonui_persist_is_disabled; then
            echo " 息屏光点 : 已隐藏 (use_prox=0) -> ✅ 已生效 (QSH 已加载)"
        else
            echo " 息屏光点 : 已隐藏 (use_prox=0) -> ⚠️ 文件已挂载但 QSH 缓存未更新，请重启"
        fi
    else
        echo " 息屏光点 : 已开启隐藏 -> ❌ oem_nonui.json 未挂载 (检查 /odm 挂载支持)"
    fi
elif aod_is_ltpo_device; then
    echo " 息屏光点 : 无需处理 (LTPO 机型物理无闪烁，保持原厂默认)"
elif [ -n "$SRC_NONUI" ]; then
    if aod_nonui_persist_is_disabled; then
        echo " 息屏光点 : 原厂默认 -> ⚠️ QSH 缓存残留禁用状态，请重刷选【音量+】后重启"
    else
        echo " 息屏光点 : 原厂默认 (保留满血红外防误触)"
    fi
else
    echo " 息屏光点 : 不支持隐藏 (当前机型未开放外部开关，保持原厂默认)"
fi

echo ""
echo "[3. 系统全屏AOD实时状态]"
AOD_MODE="$(settings get secure aod_mode 2>/dev/null | tr -d '\r\n')"
if [ -z "$AOD_MODE" ] || [ "$AOD_MODE" = "null" ]; then
    AOD_MODE="$(settings get secure aod_mode_user_set 2>/dev/null | tr -d '\r\n')"
fi
FS_SUP="$(settings get secure full_screen_aod_support 2>/dev/null | tr -d '\r\n')"
FS_ON="$(settings get secure full_screen_aod_on 2>/dev/null | tr -d '\r\n')"
FS_RSN="$(settings get secure full_screen_aod_disable_reason 2>/dev/null | tr -d '\r\n')"
AOD_STY="$(settings get secure aod_show_style 2>/dev/null | tr -d '\r\n')"
DOZE_ON="$(settings get secure doze_always_on 2>/dev/null | tr -d '\r\n')"
PWR_SAVE="$(settings get system POWER_SAVE_MODE_OPEN 2>/dev/null | tr -d '\r\n')"
if [ -z "$PWR_SAVE" ] || [ "$PWR_SAVE" = "null" ]; then
    PWR_SAVE="$(settings get global low_power 2>/dev/null | tr -d '\r\n')"
fi
WP_TYPE="$(settings get secure flag_lock_wallpaper_type 2>/dev/null | tr -d '\r\n')"

echo " 系统支持 : full_aod_support=${FS_SUP:-null} | full_on=${FS_ON:-null} | aod_mode=${AOD_MODE:-null}"
echo " 模式/省电: reason=${FS_RSN:-null} | style=${AOD_STY:-null} | doze=${DOZE_ON:-null} | 省电=${PWR_SAVE:-0}"
if [ "$WP_TYPE" = "super_wallpaper" ]; then
    echo " 锁屏壁纸 : ⚠️ super_wallpaper (与全屏AOD冲突，请换普通/景深壁纸)"
else
    echo " 锁屏壁纸 : ${WP_TYPE:-null}"
fi
if [ -r "/sys/class/mi_display/disp-DSI-0/fullscreen_aod_status" ]; then
    K_STAT="$(cat /sys/class/mi_display/disp-DSI-0/fullscreen_aod_status 2>/dev/null | tr -d '\r\n')"
    echo " 内核状态 : fullscreen_aod_status=${K_STAT}"
fi

echo ""
echo "[4. 防砖与运行日志 (最近5条)]"
if [ -f "$MODDIR/disable" ]; then
    echo " 模块状态 : ❌ 已禁用 (disable 存在)"
elif [ -f "$STATE_DIR/boot_pending" ]; then
    BP_STG="$(aod_read_kv "$STATE_DIR/boot_pending" "stage")"
    echo " 模块状态 : ⚠️ 存在未清除的 boot_pending (stage=${BP_STG:-unknown})"
else
    echo " 模块状态 : ✅ 正常"
fi
if [ -f "$STATE_DIR/runtime.log" ]; then
    tail -n 5 "$STATE_DIR/runtime.log" 2>/dev/null
elif [ -f "$STATE_DIR/install.log" ]; then
    tail -n 5 "$STATE_DIR/install.log" 2>/dev/null
else
    echo " (暂无运行日志，请先重启手机)"
fi

echo "========================================"
echo " 如遇异常，请将本页面完整截图反馈给作者。"
echo "========================================"
exit 0
