package io.github.hyperos.aod.helper.mtk;

import android.os.Build;
import android.service.dreams.DreamService;
import android.view.Display;

import java.lang.reflect.Method;
import java.util.Locale;

import de.robv.android.xposed.IXposedHookLoadPackage;
import de.robv.android.xposed.XC_MethodHook;
import de.robv.android.xposed.XposedBridge;
import de.robv.android.xposed.XposedHelpers;
import de.robv.android.xposed.callbacks.XC_LoadPackage;

/**
 * HyperOS AOD Helper - MediaTek Companion LSPosed Module
 *
 * Credits:
 * - MediaTek mode-25 fallback & HyperOS 3 compat approach: @酷安 枫城念旧
 * - Redmi K60 Ultra 10s DOZE_SUSPEND anti-flicker approach: @酷安 小智乃敲可爱
 */
public final class MtkAodHookEntry implements IXposedHookLoadPackage {

    private static final String TAG = "[HyperOS-AOD-MTK] ";

    @Override
    public void handleLoadPackage(XC_LoadPackage.LoadPackageParam lpparam) {
        if (lpparam == null || lpparam.packageName == null) {
            return;
        }

        final String pkg = lpparam.packageName;
        if (!"android".equals(pkg) && !"com.android.systemui".equals(pkg)) {
            return;
        }

        if (!isMediaTekDevice()) {
            log("Non-MediaTek device detected (hw=" + Build.HARDWARE + "), skipping all hooks.");
            return;
        }

        if ("android".equals(pkg)) {
            hookSystemFramework(lpparam.classLoader);
        } else if ("com.android.systemui".equals(pkg)) {
            hookSystemUiForK60Ultra(lpparam.classLoader);
        }
    }

    /**
     * System Framework (system_server) hooks for all MediaTek devices:
     * Keep DisplayFeatureManagerServiceImpl.mIsFullAod = false and skip notifying
     * SurfaceFlinger (transact 31120) when enabling Full-Screen AOD.
     * This routes DOZE brightness to native mode-25 (fixing sleep-death and
     * restoring bright/dark auto-switching) and avoids crashes on HyperOS 3 builds
     * whose libmisurfaceflinger.so lacks Full-Screen AOD support.
     */
    private void hookSystemFramework(ClassLoader classLoader) {
        try {
            Class<?> dfmsImpl = XposedHelpers.findClassIfExists(
                    "com.android.server.display.DisplayFeatureManagerServiceImpl",
                    classLoader
            );
            if (dfmsImpl != null) {
                int c1 = XposedBridge.hookAllMethods(dfmsImpl, "updateFullAodState", new XC_MethodHook() {
                    @Override
                    protected void beforeHookedMethod(MethodHookParam param) {
                        if (param.args == null) {
                            return;
                        }
                        for (Object arg : param.args) {
                            if (Boolean.TRUE.equals(arg)) {
                                param.setResult(null);
                                return;
                            }
                        }
                    }
                }).size();

                int c2 = XposedBridge.hookAllMethods(dfmsImpl, "isFullAodState", new XC_MethodHook() {
                    @Override
                    protected void beforeHookedMethod(MethodHookParam param) {
                        param.setResult(Boolean.FALSE);
                    }
                }).size();

                log("Hooked DisplayFeatureManagerServiceImpl: updateFullAodState=" + c1 + ", isFullAodState=" + c2);
            } else {
                log("Class not found: DisplayFeatureManagerServiceImpl");
            }
        } catch (Throwable t) {
            log("Failed to hook DisplayFeatureManagerServiceImpl: " + t);
        }

        try {
            Class<?> dfms = XposedHelpers.findClassIfExists(
                    "com.android.server.display.DisplayFeatureManagerService",
                    classLoader
            );
            if (dfms != null) {
                int c3 = XposedBridge.hookAllMethods(dfms, "setFullAodState", new XC_MethodHook() {
                    @Override
                    protected void beforeHookedMethod(MethodHookParam param) {
                        if (param.args == null || param.args.length == 0) {
                            return;
                        }
                        Object stateArg = (param.args.length == 1) ? param.args[0] : param.args[1];
                        if (stateArg instanceof Integer && ((Integer) stateArg) == 1) {
                            param.setResult(null);
                        }
                    }
                }).size();
                log("Hooked DisplayFeatureManagerService.setFullAodState=" + c3);
            }
        } catch (Throwable t) {
            log("Failed to hook DisplayFeatureManagerService: " + t);
        }
    }

    /**
     * SystemUI hooks strictly limited to Redmi K60 Ultra (corot):
     * Rewrite Display.STATE_DOZE_SUSPEND (4) -> Display.STATE_DOZE (3) to prevent
     * severe panel flicker after ~10s in LP2 suspend mode.
     */
    private void hookSystemUiForK60Ultra(ClassLoader classLoader) {
        if (!isK60Ultra()) {
            log("Device is not Redmi K60 Ultra (corot), skipping DOZE_SUSPEND anti-flicker hook.");
            return;
        }

        final XC_MethodHook rewriteSuspendToDoze = new XC_MethodHook() {
            @Override
            protected void beforeHookedMethod(MethodHookParam param) {
                if (param.args != null && param.args.length >= 1
                        && param.args[0] instanceof Integer
                        && ((Integer) param.args[0]) == Display.STATE_DOZE_SUSPEND) {
                    param.args[0] = Display.STATE_DOZE;
                }
            }
        };

        try {
            int c1 = XposedBridge.hookAllMethods(DreamService.class, "setDozeScreenState", rewriteSuspendToDoze).size();
            log("K60 Ultra (corot): hooked DreamService.setDozeScreenState=" + c1);
        } catch (Throwable t) {
            log("Failed to hook DreamService.setDozeScreenState: " + t);
        }

        try {
            Class<?> dozeService = XposedHelpers.findClassIfExists(
                    "com.android.systemui.doze.DozeService",
                    classLoader
            );
            if (dozeService != null) {
                int c2 = XposedBridge.hookAllMethods(dozeService, "setDozeScreenState", rewriteSuspendToDoze).size();
                log("K60 Ultra (corot): hooked DozeService.setDozeScreenState=" + c2);
            }
        } catch (Throwable t) {
            log("Failed to hook DozeService.setDozeScreenState: " + t);
        }
    }

    private static boolean isMediaTekDevice() {
        String[] candidates = new String[] {
                Build.HARDWARE,
                getSystemProperty("ro.hardware"),
                getSystemProperty("ro.board.platform"),
                getSystemProperty("ro.soc.manufacturer"),
                getSystemProperty("ro.hardware.chipname")
        };
        for (String val : candidates) {
            if (val == null || val.isEmpty()) {
                continue;
            }
            String lower = val.toLowerCase(Locale.ROOT);
            if (lower.startsWith("mt") || lower.contains("mediatek") || lower.contains("mtk")) {
                return true;
            }
        }
        return false;
    }

    private static boolean isK60Ultra() {
        String[] devs = new String[] {
                Build.DEVICE,
                getSystemProperty("ro.product.device"),
                getSystemProperty("ro.product.vendor.device"),
                getSystemProperty("ro.product.odm.device")
        };
        for (String dev : devs) {
            if ("corot".equalsIgnoreCase(dev)) {
                return true;
            }
        }
        return false;
    }

    private static String getSystemProperty(String key) {
        try {
            Class<?> sp = Class.forName("android.os.SystemProperties");
            Method get = sp.getMethod("get", String.class, String.class);
            Object res = get.invoke(null, key, "");
            return res != null ? res.toString().trim() : "";
        } catch (Throwable ignored) {
            return "";
        }
    }

    private static void log(String msg) {
        try {
            XposedBridge.log(TAG + msg);
        } catch (Throwable ignored) {
        }
    }
}
