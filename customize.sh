#!/system/bin/sh
# HyperOS AOD Helper - Installation Script

SKIPUNZIP=0

. "$MODPATH/common.sh"

AOD_LOG_FILE="$MODPATH/.state/install.log"
mkdir -p "$MODPATH/.state" 2>/dev/null

ui_print "****************************************"
ui_print "  HyperOS AOD Helper"
ui_print "  Author: GloamingCity"
ui_print "****************************************"

ui_print "- 正在检测设备环境与原机配置..."

if ! aod_prepare_files "$MODPATH"; then
    ui_print "! 兼容性预检未通过: $AOD_LAST_ERR"
    ui_print "! 为防止系统异常，已中止安装。"
    abort "安装中止: $AOD_LAST_ERR"
fi

ui_print "- 设备代号: $AOD_RESULT_DEV"
ui_print "- Root 环境: $AOD_RESULT_ROOT"
ui_print "- 源配置文件: $AOD_RESULT_XML"
ui_print "- 挂载方式: $AOD_RESULT_STRATEGY_DESC"

if [ "$AOD_RESULT_STRATEGY" = "self_mount" ]; then
    ui_print "! 未检测到已启用的元模块，已自动切换为【模块自挂载兜底】模式"
    ui_print "! 提示: 如需更好的隐藏效果与分区兼容性，建议刷入 NoMount 等元模块"
fi

if [ "$AOD_RESULT_FOLD" = "1" ]; then
    ui_print "- 折叠屏兼容: 已启用 (同步解锁内屏全屏息屏)"
fi
if [ "$AOD_RESULT_RRO" = "1" ]; then
    ui_print "- 低算力兼容包 (RRO): 已自动启用"
else
    ui_print "- 低算力兼容包 (RRO): 当前机型无需启用，已跳过"
fi
ui_print "- LTPS 时长限制解锁: ro.vendor.mi_sf.ltps.support=false"

aod_set_description "$MODPATH" "$AOD_BASE_DESC"

set_perm_recursive "$MODPATH" 0 0 0755 0644
chmod 0755 "$MODPATH/common.sh" "$MODPATH/post-fs-data.sh" "$MODPATH/service.sh" "$MODPATH/boot-completed.sh" "$MODPATH/uninstall.sh" "$MODPATH/action.sh" 2>/dev/null

ui_print "- 安装完成，请重启手机以生效！"
ui_print "- 提示: 如使用超级壁纸请先切普通/景深锁屏壁纸，再前往「个性化 -> 息屏」开启。"
ui_print "- 反馈: 如遇异常可在模块列表点击「执行」按钮生成诊断报告并截图反馈。"
