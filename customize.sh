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

aod_check_sf_fullscreen_support
if [ $? -eq 1 ]; then
    ui_print "! 兼容性预检未通过: $AOD_SF_UNSUPPORTED_ERR"
    ui_print "! 为防止重启卡屏，已中止安装。"
    abort "安装中止: $AOD_SF_UNSUPPORTED_ERR"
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

# 若用户选择保持/切回原厂默认，立即还原可能残留的 QSH persist 缓存
if [ "$HIDE_DOTS" = "0" ]; then
    aod_restore_nonui_persist "$MODPATH"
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

ui_print "- 安装完成，请重启手机以生效！"
ui_print "- 防砖提示: 本模块自带防砖，若卡第一屏或第二屏，请直接长按电源键强制重启一次即可自动禁用本模块进入系统，无需触发救砖停用所有模块；若重启后仍卡第一屏或第二屏，再触发救砖停用所有模块。"
ui_print "- 提示: 如使用超级壁纸请先切普通/景深锁屏壁纸，再前往「个性化 -> 息屏」开启。"
ui_print "- 反馈: 如遇异常可在模块列表点击「执行」按钮生成诊断报告并截图反馈。"
