# HyperOS AOD Helper

为小米 / Redmi HyperOS LTPS 机型原生解锁**全天候全屏息屏显示**（息屏样式与锁屏一致 + 始终显示）的通用 Root 模块。

- **作者**：GloamingCity
- **模块 ID**：`hyperos-aod-helper`
- **兼容性**：高通 & 天玑平台 / 直板 & 折叠屏 / Magisk & KernelSU & APatch（自动适配 `NoMount`、`mountify`、`hybrid_mount`、`meta-overlayfs` 等元模块）

## 工作原理（零 Hook、零 LSPosed 依赖）

模块不 Hook 任何系统进程，直接打通 HyperOS 官方全屏息屏配置链路：

1. **动态修补本机 `device_features/<device>.xml`**：
   - 仅基于当前手机原厂配置安全插入 `<bool name="support_aod_fullscreen">true</bool>`（折叠屏自动补充 `inner_screen_support_aod_fullscreen`）。
   - 同时作用于 `MIUIAod`、`MiuiSystemUI`（原生实例化 `MiuiFullAodManager`）、`MiWallpaper`、`system_server`（`DozeBrightnessStrategyImpl` 亮度策略与 `WallpaperControllerImpl`）及内核显示驱动通知链。
   - 每次系统 OTA 更新后，启动早期自动检测原机 XML 哈希变化并基于新版配置重新生成，避免旧配置覆盖新系统。
2. **解除 LTPS 显示时长限制 (`system.prop`)**：
   - 设置 `ro.vendor.mi_sf.ltps.support=false`，解锁部分 LTPS 机型被隐藏的“始终显示”时长选项。
   - 不伪装 `ro.vendor.mi_sf.ltpo.support`，也不修改仅用于刷新率悬浮窗显示的 `ro.vendor.mi_sf.aod_mode_ddic_refresh_rate`。
3. **按需低算力兼容包（内置无代码 RRO APK）**：
   - 内置纯资源静态 RRO（`io.github.hyperos.aod.helper`），仅覆盖 `com.android.systemui` 的 `config_support_aod_feature_for_device=true`。
   - 仅当设备 `persist.sys.computilityV2.devicelevel < 4` 且当前 `MiuiSystemUI` 包含该校验项时自动挂载；旗舰机型默认跳过，零额外开销。
4. **事前预检 + 单标记防砖保护**：
   - 安装时校验原机是否支持基础息屏（`support_aod=true`）及 XML 合法性，不支持直接中止安装。
   - 每次开机在 `post-fs-data` 写入待确认标记并在开机完成后清除；若开机异常卡死被强制重启，下次启动自动触发防砖保护并禁用模块。

## 使用说明

1. 在 Magisk / KernelSU / APatch 中刷入 `release/HyperOS-AOD-Helper-v*.zip` 并重启。
2. 如当前锁屏使用超级壁纸，请先切换为普通壁纸或景深锁屏壁纸（超级壁纸自带独立息屏机制）。
3. 前往 **设置 -> 个性化 -> 息屏**，将息屏样式设为与锁屏一致，显示时间设为 **始终显示**。

## 关于 LTPS 刷新率与耗电说明

- LTPS 面板受限于多晶硅 TFT 物理漏电特性，在息屏 `DOZE_SUSPEND` 下由 DDIC 内部自刷新 GRAM（通常为 30Hz），无法通过软件属性变为物理 1Hz。
- 网络流传的 `ro.vendor.mi_sf.aod_mode_ddic_refresh_rate=1` 经逆向确认仅影响 SurfaceFlinger 刷新率悬浮窗数值，不会降低面板真实刷新率，因此本模块不写入该属性。
