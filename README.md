# HyperOS AOD Helper

适用于小米 / REDMI HyperOS LTPS 屏幕机型的通用面具模块，以原生配置方式解锁**全天候全屏息屏显示**（息屏样式与锁屏一致 + 始终显示）。

本模块开发由 Gemini 4 Neon 完成。

> **测试声明**  
> 本模块目前仅在 **REDMI K100 Pro Max（HyperOS 4.0.9.0）** 上完成实机测试；其余机型（含**天玑平台机型**及折叠屏机型）为基于系统机制的理论适配，刷入前请做好数据备份，欢迎在 Issue 中反馈机型适配情况。

---

## 模块信息

- **模块名称**：HyperOS AOD Helper
- **模块 ID**：`hyperos-aod-helper`
- **当前版本**：`v1.1.0`（`versionCode: 110`）
- **作者**：GloamingCity
- **适用框架**：KernelSU、APatch、Magisk

---

## 核心功能

- **原生解锁全天候全屏息屏显示（零 Hook / 无需 LSPosed）**
  - 动态基于本机原厂 `device_features/<device>.xml` 安全启用 `support_aod_fullscreen=true`（折叠屏机型自动同步启用内屏配置 `inner_screen_support_aod_fullscreen=true`）。
  - 全屏息屏引擎、自动亮度策略、锁屏壁纸联动及内核显示状态全部由系统原生接管，不 Hook 任何系统进程，具备良好的跨版本稳定性。
- **解除 LTPS 时长限制**
  - 通过 `system.prop` 设置 `ro.vendor.mi_sf.ltps.support=false`，解除部分 LTPS 机型对“始终显示”等显示时长模式的隐藏限制。
  - 保持克制：不伪装 `ro.vendor.mi_sf.ltpo.support`，不写入仅影响刷新率悬浮窗显示数值的无效属性。
- **按需低算力兼容（内置无代码 RRO）**
  - 仅在检测到设备算力等级 `persist.sys.computilityV2.devicelevel < 4` 且当前 `MiuiSystemUI` 包含对应校验项时，才自动挂载内置纯资源 RRO 覆盖包；高算力机型或无该门槛的机型自动跳过，零额外开销。
- **全主流元模块优先 + 无元模块自挂载兜底 + OTA 自动同步**
  - **元模块优先**：自动识别当前挂载环境并按对应规范生成目录与分区软链，完整适配 **NoMount**（独立分区根路径 VFS 重定向）、**Hybrid Mount**、**Mountify**、**Magic Mount（`meta-magic_mount-rs` / `meta-mm`）**、**meta-overlayfs** 以及 **Magisk** 原生挂载。
  - **无元模块自挂载兜底**：在 KernelSU / APatch 下若未安装元模块或元模块被禁用，模块自动切换为安全自挂载模式（`mount --bind` 覆盖目标 XML，低算力 RRO 尝试只读 OverlayFS 叠加），并在刷入日志中明确提示当前走元模块还是自挂载（如需更好隐藏效果推荐搭配 **NoMount**）。
  - **OTA 自动同步**：每次开机在挂载前自动校验原机 `device_features` XML 哈希与挂载环境变化，系统升级或切换元模块后自动重新生成配置。
- **一键诊断报告（管理器「执行」按钮）**
  - 支持在 KernelSU / APatch / Magisk 模块列表点击 **「执行 / 操作」** 按钮，一屏输出设备型号、芯片算力、元模块与挂载方式、XML 与 RRO 实际生效校验、系统全屏 AOD 实时开关/禁用原因/锁屏壁纸类型以及最近运行日志，方便直接截图反馈排查问题。
- **开机缓存预热**
  - 开机完成后在后台无感预读 `MIUIAod` 组件文件至系统内存缓存，减轻首次锁屏冷加载读盘开销。

---

## 理论适配范围

- **系统要求**：搭载小米 **HyperOS** 且原厂支持基础息屏显示（`support_aod=true`）的 OLED LTPS 机型。
- **平台兼容**：理论同时兼容**高通骁龙**与**联发科天玑**（如 REDMI K80 Ultra / K60 Ultra 等）平台，支持直板与折叠屏设备。
- **不适用机型**：原厂不支持基础息屏显示的 LCD 机型（安装期预检会自动拦截并中止刷入）。

---

## 防砖保护机制

1. **安装期与启动前预检**：
   - 自动检查原机 `device_features` 文件存在性、基础息屏支持状态以及修补后 XML 的结构完整性；任何校验不通过均中止安装或自动跳过挂载，避免损坏配置进入系统。
2. **启动异常单标记自动熔断**：
   - 每次开机在 `post-fs-data` 阶段写入待确认标记，进入系统开机完成后自动清除。
   - 若启动异常卡在开机画面，长按电源键强制重启一次，下次启动将自动检测到上次开机未完成，立即清空挂载树、自动禁用本模块并安全进入桌面。
3. **模块页状态描述**：
   - 正常生效：`✅ 为小米 / REDMI LTPS 机型解锁全屏AOD。`
   - 挂载未生效：`⚠️ 模块已启用但配置未生效，请点击「执行」查看诊断。`
   - 触发防砖：`❌ 已触发防砖保护并自动禁用。`
4. **通用安全模式兜底**：如遇极端异常，KernelSU 用户可在开机第一屏 Logo 后、进入开机动画前快速连续按 **音量下键 3 次以上** 进入安全模式禁用全部模块。

---

## 内置 RRO 兼容包与签名校验

模块内 `assets/FullAodCompatOverlay.apk` 为 Android 原生静态资源覆盖包（**零 Java 代码、无桌面图标、无需 LSPosed 或勾选作用域**），仅包含对 `com.android.systemui` 布尔资源 `config_support_aod_feature_for_device=true` 的单行覆写，完整源码位于本仓库 [rro_src/](rro_src/) 目录可供核验。

- **包名**：`io.github.hyperos.aod.helper`
- **版本**：`1.1.0`（`versionCode: 110`）
- **SDK 范围**：`minSdk 31` / `targetSdk 37`（Android 17）
- **APK SHA-256**：`ff69c671c71cfea75a5e1b1f349e7cd1035b3f899ff9f0c694f66487a80a5632`
- **签名证书 DN**：`CN=HyperOS AOD Helper, OU=RRO, O=GloamingCity, L=CN, ST=CN, C=CN`
- **签名证书 SHA-256 指纹**：`e1b23325710dd2b855afae31d946f0e3e245088da0bea0b4c9884abd728de26c`
- **签名证书 SHA-1 指纹**：`90e871d6a93ec3d6889ff4c4192beffbf754d4dc`

---

## 安装与使用

1. 前往 [Releases](https://github.com/GloamingCity/HyperOS-AOD-Helper/releases) 页面下载最新 `.zip` 模块包。
2. 在 KernelSU / APatch / Magisk 管理器中刷入并重启手机。
3. 若当前使用**超级壁纸**，请先切换为普通壁纸或景深锁屏壁纸（超级壁纸自带独立息屏逻辑）。
4. 前往 **设置 -> 个性化 -> 息屏**，将息屏样式设为与锁屏一致，并将显示时间设为 **始终显示**。

---

## 注意事项

- **刷新率与耗电**：受限于 LTPS 面板的物理背板特性，息屏 `DOZE_SUSPEND` 下面板由 DDIC 按出厂设定自刷新（通常为 30Hz），无法通过软件手段降至物理 1Hz，开启全天候全屏息屏后待机耗电量会高于局部黑色息屏或真 LTPO 机型。
- **重启后首次锁屏**：每次重启解锁后**第一次**锁屏时，系统需要按需冷加载 `MiuiDozeService` 与全屏息屏渲染视图，可能出现约 1 秒左右短暂延迟，此为 HyperOS 原生懒加载机制所致，从第二次锁屏起即恢复正常过渡速度。

---

## 开源协议与免责声明

- 本项目采用 **GPL-3.0** 协议开源，详见 [LICENSE](LICENSE)。
- 刷入系统级面具模块存在一定风险，请务必提前做好重要数据备份；因使用本模块造成的任何数据损失或设备异常需由使用者自行承担。
