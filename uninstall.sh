#!/system/bin/sh
# HyperOS AOD Helper - Uninstall cleanup

MODDIR="${0%/*}"
if [ -f "$MODDIR/common.sh" ]; then
    . "$MODDIR/common.sh"
    aod_restore_nonui_persist "$MODDIR"
fi
rm -rf "$MODDIR/.state" "$MODDIR/.payload" 2>/dev/null
exit 0
