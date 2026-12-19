#!/system/bin/sh
# HyperOS AOD Helper - Installation Script

SKIPUNZIP=0

. "$MODPATH/common.sh"

AOD_LOG_FILE="$MODPATH/.state/install.log"
mkdir -p "$MODPATH/.state" 2>/dev/null

# 覆盖升级时继承旧版保存的原厂 QSH 传感器缓存备份，防止原厂备份丢失
OLD_MODDIR="/data/adb/modules/hyperos-aod-helper"
if [ -f "$OLD_MODDIR/.state/oem_nonui.feature.bak" ] && [ ! -f "$MODPATH/.state/oem_nonui.feature.bak" ]; then
    cp -f "$OLD_MODDIR/.state/oem_nonui.feature.bak" "$MODPATH/.state/oem_nonui.feature.bak" 2>/dev/null
fi

ui_print "****************************************"
ui_print "  HyperOS AOD Helper"
ui_print "  Author: GloamingCity"
ui_print "****************************************"

ui_print "- 正在检测设备环境与原机配置..."

# 先完成基础兼容性预检，不支持的机型（如 LCD）直接中止，无需让用户按键选择
PRE_DEV="$(aod_get_device)"
if [ -z "$PRE_DEV" ]; then
    abort "安装中止: 无法读取设备代号 (ro.product.device)"
fi
PRE_XML="$(aod_find_device_feature_xml "$PRE_DEV")"
if [ -z "$PRE_XML" ]; then
    abort "安装中止: 未找到设备特征配置 (${PRE_DEV}.xml)，非小米/HyperOS 机型？"
fi
PRE_ERR="$(aod_check_basic_support "$PRE_XML")"
if [ $? -ne 0 ]; then
    ui_print "! 兼容性预检未通过: $PRE_ERR"
    ui_print "! 为防止系统异常，已中止安装。"
    abort "安装中止: $PRE_ERR"
fi

IS_MTK="0"
IS_K60U="0"
HAS_LSP="0"
MTK_SF_BYPASS="0"
MTK_LSP_STATUS="skip"

if aod_is_mtk_device; then
    IS_MTK="1"
    if aod_is_k60_ultra; then
        IS_K60U="1"
    fi
    if aod_has_lsposed; then
        HAS_LSP="1"
    fi
fi

aod_check_sf_fullscreen_support
SF_RC=$?
if [ "$SF_RC" -eq 1 ]; then
    if [ "$IS_MTK" = "1" ]; then
        if [ "$HAS_LSP" = "1" ]; then
            MTK_SF_BYPASS="1"
            aod_log "天玑机型底层未检测到全屏AOD支持（如 HyperOS 3），但已检测到 LSPosed，允许放行并交由天玑伴侣 Hook 接管"
        else
            ui_print "! 兼容性预检未通过: $AOD_MTK_OS3_NO_LSP_ERR"
            ui_print "! 为防止重启卡屏，已中止安装。"
            abort "安装中止: $AOD_MTK_OS3_NO_LSP_ERR"
        fi
    else
        ui_print "! 兼容性预检未通过: $AOD_SF_UNSUPPORTED_ERR"
        ui_print "! 为防止重启卡屏，已中止安装。"
        abort "安装中止: $AOD_SF_UNSUPPORTED_ERR"
    fi
fi

# 高通 QSH 机型交互选择：LTPO 机型直接跳过；LTPS 高通 QSH 机型提供音量键选择；其余（如天玑）跳过并提示
HIDE_DOTS="0"
IS_LTPO="0"
if aod_is_ltpo_device; then
    IS_LTPO="1"
fi
NONUI_JSON="$(aod_find_nonui_json)"
if [ "$IS_LTPO" = "1" ]; then
    ui_print "----------------------------------------"
    ui_print " [提示] 全屏AOD「前摄下方双小白点」说明"
    ui_print "----------------------------------------"
    ui_print " 说明：部分 LTPS 机型开启全屏AOD后，靠近直视"
    ui_print " 前摄下方可能出现屏下红外接近传感器的微弱闪烁"
    ui_print " 小白点（无任何负面影响，不伤屏幕，原厂预期现象）。"
    ui_print ""
    ui_print " 当前机型为 LTPO 机型，其 IGZO 背板物理上不受"
    ui_print " 屏下红外光干扰，不会出现该闪烁小白点，已自动"
    ui_print " 跳过音量键选择并保持原厂满血红外防误触。"
    ui_print "----------------------------------------"
elif [ -n "$NONUI_JSON" ]; then
    ui_print "----------------------------------------"
    ui_print " [可选功能] 全屏AOD「前摄下方双小白点」处理"
    ui_print "----------------------------------------"
    ui_print " 说明：部分 LTPS 机型开启全屏AOD后，靠近直视"
    ui_print " 前摄下方可见 2 个极小的白色光点微弱闪烁。"
    ui_print " 这是屏下红外接近传感器的正常测距光脉冲，"
    ui_print " 不会烧屏、不伤屏幕与传感器，也不增加额外耗电"
    ui_print " （默认局部息屏下它本来也在以同样频率工作，"
    ui_print " 只是纯黑像素熄灭时不显现，正常使用距离很难察觉）。"
    ui_print ""
    ui_print " 请按音量键选择方案："
    ui_print ""
    ui_print " 【音量 + 键】保持原厂默认（推荐）"
    ui_print "   - 满血防误触：倒扣、放口袋、正面盖物均瞬间黑屏"
    ui_print "   - 视觉观感：前摄下方有红外闪烁小白点，不仔细看看不出来"
    ui_print "   - 安全性：无任何负面影响，不伤屏幕，原厂预期现象"
    ui_print "   - 隐藏技巧：若锁屏壁纸顶部（前摄下方）为纯黑色，也可无副作用消除小白点"
    ui_print ""
    ui_print " 【音量 - 键】隐藏闪烁小白点（息屏时屏下红外接近传感器不被调用，全屏、局部、纯黑息屏均生效）"
    ui_print "   - 视觉观感：前摄下方 2 个闪烁小白点彻底消失"
    ui_print "   - 已知副作用（防误触变弱）："
    ui_print "     1. 倒扣桌面：延迟约 5 秒才完全黑屏"
    ui_print "     2. 放入口袋：延迟约 5 秒黑屏或无法彻底黑屏，且可能误触指纹"
    ui_print "     3. 正面盖物：无法彻底黑屏，仅降至2nit极暗"
    ui_print ""
    ui_print " >>> 请按音量键：[音量+] 原厂默认  /  [音量-] 隐藏小白点 ..."

    aod_wait_volume_key 0 "$MODPATH/.state"
    KEY_RC=$?
    case "$KEY_RC" in
        0)
            HIDE_DOTS="0"
            ui_print " >>> 已选择【音量 +】：保持原厂默认（保留满血红外防误触）"
            ;;
        1)
            HIDE_DOTS="1"
            ui_print " >>> 已选择【音量 -】：隐藏闪烁小白点（关闭 NonUi 红外辅助）"
            ;;
        *)
            HIDE_DOTS="0"
            ui_print " >>> 未能读取音量键事件，已默认选择：保持原厂默认"
            ;;
    esac
    ui_print "----------------------------------------"
else
    ui_print "----------------------------------------"
    ui_print " [提示] 全屏AOD「前摄下方双小白点」说明"
    ui_print "----------------------------------------"
    ui_print " 说明：部分 LTPS 机型开启全屏AOD后，靠近直视"
    ui_print " 前摄下方可能出现屏下红外接近传感器的微弱闪烁"
    ui_print " 小白点（无任何负面影响，不伤屏幕，原厂预期现象）。"
    ui_print ""
    ui_print " 当前机型不支持通过模块隐藏该小白点，已自动"
    ui_print " 跳过音量键选择并保持原厂默认。"
    ui_print " - 隐藏技巧：若锁屏壁纸顶部（前摄下方）为纯黑色，"
    ui_print "   也可无副作用消除小白点。"
    ui_print "----------------------------------------"
fi

printf '%s\n' "$HIDE_DOTS" > "$MODPATH/.state/hide_prox_dots"
printf '%s\n' "$IS_MTK" > "$MODPATH/.state/is_mtk"
printf '%s\n' "$IS_K60U" > "$MODPATH/.state/is_k60u"
printf '%s\n' "$MTK_SF_BYPASS" > "$MODPATH/.state/mtk_sf_bypass"
rm -f "$MODPATH/.state/pending_mtk_lsp_install" 2>/dev/null

# 若用户选择保持/切回原厂默认，立即还原可能残留的 QSH persist 缓存
if [ "$HIDE_DOTS" = "0" ]; then
    aod_restore_nonui_persist "$MODPATH"
fi

# 天玑机型专属：按机型自动安装对应推荐作用域的内置 LSPosed 伴侣 APK 并输出分流说明（高通等非天玑机型完全跳过）
if [ "$IS_MTK" = "1" ]; then
    MTK_APK_FILE="$(aod_get_mtk_lsp_filename)"
    if [ "$BOOTMODE" = "true" ] && [ -f "$MODPATH/assets/$MTK_APK_FILE" ]; then
        if aod_install_mtk_lsp_apk "$MODPATH"; then
            MTK_LSP_STATUS="installed"
        else
            MTK_LSP_STATUS="pending"
            printf '1\n' > "$MODPATH/.state/pending_mtk_lsp_install"
            if [ -d "/sdcard/Download" ]; then
                cp -f "$MODPATH/assets/$MTK_APK_FILE" "/sdcard/Download/$MTK_APK_FILE" 2>/dev/null || true
            fi
        fi
    else
        MTK_LSP_STATUS="pending"
        printf '1\n' > "$MODPATH/.state/pending_mtk_lsp_install"
    fi

    if [ "$IS_K60U" = "1" ]; then
        ui_print " [天玑适配] 红米 K60 Ultra 专属 LSPosed 伴侣说明"
        ui_print "----------------------------------------"
        ui_print " 检测到当前为天玑机型（红米 K60 Ultra），受限于"
        ui_print " 原厂驱动策略，天玑机型需配合 LSPosed 伴侣模块"
        ui_print " 以修复捂黑睡死、10秒后亮度异常、息屏10秒屏闪，"
        ui_print " 并尝试兼容天玑 HyperOS 3。"
        ui_print ""
        if [ "$MTK_LSP_STATUS" = "installed" ]; then
            ui_print " 已自动安装内置伴侣模块（无桌面图标）："
            ui_print "   名称: $AOD_MTK_LSP_NAME"
            ui_print "   包名: $AOD_MTK_LSP_PKG"
        else
            ui_print " 当前环境暂无法直接静默安装伴侣 APK，已安排在"
            ui_print " 开机后自动补装（同时已备份至 Download 目录）："
            ui_print "   $MTK_APK_FILE"
        fi
        ui_print ""
        if [ "$HAS_LSP" = "1" ]; then
            ui_print " 请打开 LSPosed 管理器启用该伴侣模块（已配置推荐"
            ui_print " 作用域，打开模块开关将自动勾选以下两项）："
        else
            ui_print " ! 未检测到 LSPosed 框架：请先安装并启用 LSPosed，"
            ui_print "   再在 LSPosed 管理器中启用该伴侣模块（已配置推荐"
            ui_print "   作用域，打开开关将自动勾选以下两项）："
        fi
        ui_print "   1. 【系统框架】必选：修复捂黑睡死与10秒后亮度异常，"
        ui_print "      并尝试兼容天玑 HyperOS 3"
        ui_print "   2. 【系统界面】K60 Ultra 专属：修复息屏10秒后明显屏闪"
        ui_print ""
        ui_print " 修复后已知问题与注意事项："
        ui_print "   - 调光限制：受限于天玑原厂驱动，修复后全屏AOD"
        ui_print "     仅支持高/低两档随环境光切换，无法无级平滑调光"
        ui_print "     （正常亮屏与锁屏不受影响）。"
        ui_print "   - 耗电提示：K60 Ultra 勾选【系统界面】修复屏闪会"
        ui_print "     阻止屏幕进入深度低功耗挂起，可能会明显增加全屏AOD"
        ui_print "     待机耗电（若更在意续航，可手动取消勾选【系统界面】）。"
        ui_print ""
        if [ "$MTK_SF_BYPASS" = "1" ]; then
            ui_print " ⚠️【重要 / 天玑 HyperOS 3 必看】切勿现在直接点重启！"
            ui_print " 检测到当前系统底层未内置全屏AOD支持（如 HyperOS 3），"
            ui_print " 本次刷入依赖天玑伴侣 Hook 绕过底层崩溃！"
            ui_print " 请务必先返回桌面打开 LSPosed 管理器，启用本伴侣模块"
            ui_print " 并确认勾选【系统框架】（防屏闪一并保留【系统界面】）"
            ui_print " 后再手动重启手机："
            ui_print "   - 若未勾选直接重启，首次开机必卡第二屏（强制重启"
            ui_print "     一次会触发防砖自动禁用本模块）；"
            ui_print "   - 勾选后再重启，即可一次重启直接生效。"
        else
            ui_print " ⚠️ 重要提醒：切勿现在直接点重启！"
            ui_print " 请先返回桌面打开 LSPosed 管理器，启用本伴侣模块"
            ui_print " 并确认勾选【系统框架】（防屏闪一并保留【系统界面】）"
            ui_print " 后再手动重启手机："
            ui_print "   - 可一次重启直接生效，避免进系统后再二次重启；"
            ui_print "   - 也可防止部分测试/移植版 HyperOS 4 首次重启卡第二屏。"
        fi
    else
        ui_print " [天玑适配] 天玑伴侣 LSPosed 模块说明"
        ui_print "----------------------------------------"
        ui_print " 检测到当前为联发科天玑机型，受限于原厂驱动策略，"
        ui_print " 天玑机型需配合 LSPosed 伴侣模块以修复息屏捂黑"
        ui_print " 睡死、10秒后亮度异常，并尝试兼容天玑 HyperOS 3。"
        ui_print ""
        if [ "$MTK_LSP_STATUS" = "installed" ]; then
            ui_print " 已自动安装内置伴侣模块（无桌面图标）："
            ui_print "   名称: $AOD_MTK_LSP_NAME"
            ui_print "   包名: $AOD_MTK_LSP_PKG"
        else
            ui_print " 当前环境暂无法直接静默安装伴侣 APK，已安排在"
            ui_print " 开机后自动补装（同时已备份至 Download 目录）："
            ui_print "   $MTK_APK_FILE"
        fi
        ui_print ""
        if [ "$HAS_LSP" = "1" ]; then
            ui_print " 请打开 LSPosed 管理器启用该伴侣模块（已配置推荐"
            ui_print " 作用域，打开模块开关将自动勾选）："
        else
            ui_print " ! 未检测到 LSPosed 框架：请先安装并启用 LSPosed，"
            ui_print "   再在 LSPosed 管理器中启用该伴侣模块（已配置推荐"
            ui_print "   作用域，打开开关将自动勾选）："
        fi
        ui_print "   - 【系统框架】必选：修复捂黑睡死与10秒后亮度异常，"
        ui_print "     并尝试兼容天玑 HyperOS 3"
        ui_print ""
        ui_print " 修复后已知问题说明："
        ui_print "   - 受限于天玑原厂驱动，修复后全屏AOD仅支持高/低"
        ui_print "     两档随环境光切换，无法像高通/LTPO机型那样无级"
        ui_print "     平滑调光（正常亮屏与锁屏不受影响）。"
        ui_print ""
        if [ "$MTK_SF_BYPASS" = "1" ]; then
            ui_print " ⚠️【重要 / 天玑 HyperOS 3 必看】切勿现在直接点重启！"
            ui_print " 检测到当前系统底层未内置全屏AOD支持（如 HyperOS 3），"
            ui_print " 本次刷入依赖天玑伴侣 Hook 绕过底层崩溃！"
            ui_print " 请务必先返回桌面打开 LSPosed 管理器，启用本伴侣模块"
            ui_print " 并确认勾选【系统框架】后再手动重启手机："
            ui_print "   - 若未勾选直接重启，首次开机必卡第二屏（强制重启"
            ui_print "     一次会触发防砖自动禁用本模块）；"
            ui_print "   - 勾选后再重启，即可一次重启直接生效。"
        else
            ui_print " ⚠️ 重要提醒：切勿现在直接点重启！"
            ui_print " 请先返回桌面打开 LSPosed 管理器，启用本伴侣模块"
            ui_print " 并确认勾选【系统框架】后再手动重启手机："
            ui_print "   - 可一次重启直接生效，避免进系统后再二次重启；"
            ui_print "   - 也可防止部分测试/移植版 HyperOS 4 首次重启卡第二屏。"
        fi
    fi
    ui_print "----------------------------------------"
fi

if ! aod_prepare_files "$MODPATH"; then
    ui_print "! 生成模块配置失败: $AOD_LAST_ERR"
    ui_print "! 为防止系统异常，已中止安装。"
    abort "安装中止: $AOD_LAST_ERR"
fi

ui_print "- 设备代号: $AOD_RESULT_DEV"
ui_print "- Root 环境: $AOD_RESULT_ROOT"
ui_print "- 源配置文件: $AOD_RESULT_XML"
ui_print "- 挂载方式: $AOD_RESULT_STRATEGY_DESC"

if [ "$AOD_RESULT_STRATEGY" = "self_mount" ]; then
    ui_print "! 未检测到已启用的元模块，已自动切换为【模块自挂载兜底】模式"
fi

if [ "$AOD_RESULT_STRATEGY" != "meta_root" ] && [ "$AOD_RESULT_ROOT" != "Magisk" ]; then
    ui_print "! 重要提示: 当前未使用 NoMount，默认「卸载模块」可能拦截系统界面读取配置"
    ui_print "! 推荐使用 NoMount，或者在管理器中对 系统界面（com.android.systemui） 与 壁纸（com.miui.miwallpaper） 关闭「卸载模块」"
fi

if [ "$AOD_RESULT_FOLD" = "1" ]; then
    ui_print "- 折叠屏兼容: 已启用 (同步解锁内屏全屏AOD)"
fi
if [ "$AOD_RESULT_RRO" = "1" ]; then
    ui_print "- 低算力兼容包 (RRO): 已自动启用"
    if [ "$AOD_RESULT_STRATEGY" = "self_mount" ] && aod_is_overlay_mount "/product/overlay"; then
        ui_print "! 注意: 当前系统 /product/overlay 已被 mi_ext 叠挂，为防嵌套叠挂卡第一屏，自挂载模式下将跳过 RRO 叠挂"
        ui_print "! 建议安装 Magic Mount 或 NoMount 等元模块以完整启用低算力 RRO"
    fi
else
    ui_print "- 低算力兼容包 (RRO): 当前机型无需启用，已跳过"
fi
if [ "$IS_MTK" = "1" ]; then
    if [ "$MTK_LSP_STATUS" = "installed" ]; then
        if [ "$IS_K60U" = "1" ]; then
            ui_print "- 天玑伴侣模块: 已自动安装（请前往 LSPosed 勾选【系统框架】与【系统界面】）"
        else
            ui_print "- 天玑伴侣模块: 已自动安装（请前往 LSPosed 勾选【系统框架】）"
        fi
    else
        ui_print "- 天玑伴侣模块: 将在开机后自动补装（详见上方说明）"
    fi
fi
if [ "$AOD_RESULT_HIDE_DOTS" = "1" ]; then
    ui_print "- 息屏光点策略: 已启用隐藏 (use_prox=0，随时可重刷选音量+或卸载还原)"
elif [ "$IS_LTPO" = "1" ]; then
    ui_print "- 息屏光点策略: LTPO 机型物理无闪烁，已自动跳过"
elif [ -n "$NONUI_JSON" ]; then
    ui_print "- 息屏光点策略: 原厂默认 (保留满血红外防误触)"
else
    ui_print "- 息屏光点策略: 当前机型不支持隐藏，保持原厂默认"
fi
ui_print "- LTPS 时长限制解锁: 开机期动态设置 ro.vendor.mi_sf.ltps.support=false"

rm -f "$MODPATH/.state/boot_pending" 2>/dev/null
aod_set_description "$MODPATH" "$AOD_BASE_DESC"

set_perm_recursive "$MODPATH" 0 0 0755 0644
chmod 0755 "$MODPATH/common.sh" "$MODPATH/post-fs-data.sh" "$MODPATH/service.sh" "$MODPATH/boot-completed.sh" "$MODPATH/uninstall.sh" "$MODPATH/action.sh" 2>/dev/null
aod_fix_dir_perms "$MODPATH"
sync 2>/dev/null || true

if [ "$MTK_SF_BYPASS" = "1" ]; then
    ui_print "- 安装完成！当前系统无底层全屏AOD支持（如 HyperOS 3），请务必先前往 LSPosed 启用并勾选伴侣模块作用域，再手动重启手机！"
elif [ "$IS_MTK" = "1" ]; then
    ui_print "- 安装完成！请先前往 LSPosed 启用并勾选伴侣模块作用域，再手动重启手机！"
else
    ui_print "- 安装完成，请重启手机以生效！"
fi
ui_print "- 防砖提示: 本模块自带防砖，若卡第一屏或第二屏，请直接长按电源键强制重启一次即可自动禁用本模块进入系统，无需触发救砖停用所有模块；若重启后仍卡第一屏或第二屏，再触发救砖停用所有模块。"
ui_print "- 提示: 如使用超级壁纸请先切普通/景深锁屏壁纸，再前往「个性化 -> 息屏」开启。"
ui_print "- 反馈: 如遇异常可在模块列表点击「执行」按钮生成诊断报告并截图反馈。"
