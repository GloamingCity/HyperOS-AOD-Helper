#!/system/bin/sh
# HyperOS AOD Helper - Uninstall cleanup

MODDIR="${0%/*}"
rm -rf "$MODDIR/.state" "$MODDIR/.payload" 2>/dev/null
exit 0
