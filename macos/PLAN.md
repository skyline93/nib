# NetStatus macOS 版 — 具体实施方案（PLAN）

> 上游需求见 [REQUIREMENTS.md](./REQUIREMENTS.md)。本文档是「怎么实现」的可执行方案，实施时按 §9 里程碑推进。

## 0. 环境约束（影响选型，先说明）

- 本机工具链：**Swift 6.4（CommandLineTools，无完整 Xcode）**，`xcodebuild` 不可用。
  → 因此**不用 `.xcodeproj`**，改用 **Swift Package Manager（SPM）+ `build.sh` 脚本**组装 `.app`。SPM 工程对仓库/CI 友好（纯文本、可 diff），且 `swift build` 在 CLT 下可用。
- 本机 macOS 27.3，但**部署目标定为 macOS 13**（`MenuBarExtra`/`SMAppService`/`Grid` 最低版本），保证分发兼容。
- `tools-version: 5.9` → 语言模式 Swift 5（最小并发检查），避免 Swift 6 严格并发带来的 `@Sendable`/`@MainActor` 麻烦。

## 1. 目录结构（实施后形态）

```
macos/
├── REQUIREMENTS.md          # 需求（已确认）
├── PLAN.md                  # 本方案
├── README.md                # 构建/运行/分发指南
├── Package.swift            # SPM 清单（executableTarget，无第三方依赖）
├── Info.plist               # .app 元数据（LSUIElement、bundle id、最低系统版本）
├── build.sh                 # swift build → 组装 .app → codesign
├── .gitignore               # .build/  build/  *.app
└── Sources/NetStatus/
    ├── NetStatusApp.swift      # @main + MenuBarExtra 场景（注意：不能叫 main.swift）
    ├── NetworkMonitor.swift    # 采样引擎（ObservableObject，驱动 UI）
    ├── TrafficLedger.swift     # 会话/今日/开机累计 + 今日持久化与重置
    ├── Settings.swift          # UserDefaults 持久化的设置模型
    ├── Notifier.swift          # 阈值系统通知 + 权限处理
    ├── Formatting.swift        # 字节/速率格式化、sparkline、进度条字符
    ├── StatusPanelView.swift   # 下拉详情面板（F7/F8/F11 + 入口按钮）
    └── SettingsView.swift      # 设置界面（F3/F4/F9/F10）
```

> ⚠️ 关键坑：Swift 中 `@main` **不能**放在名为 `main.swift` 的文件里（编译器把 `main.swift` 当作 top-level code 入口）。故入口文件命名为 `NetStatusApp.swift`。之前抢跑的草稿正是踩了这个坑，已删除。

## 2. 数据层设计

### 2.1 采样（`NetworkMonitor`）

- **数据源**：`getifaddrs()` → 遍历 `ifaddrs` 链表，取 `AF_LINK` 条目的 `if_data.ifi_ibytes / ififi_obytes`（自开机累计字节）。这与 Python 版 `psutil.net_io_counters` 底层是同一组内核计数器，**数值口径一致、可交叉验证**。
  - 内存管理：`defer { freeifaddrs(ifaddrPtr) }`。
  - 只收集 `ifa_data != nil` 的条目（即 AF_LINK），天然跳过 IPv4/IPv6 条目。
- **物理接口过滤**：`name.hasPrefix("en") && (ifa_flags & IFF_RUNNING) != 0`。
- **速率计算**：`rate = Δbytes / Δt`；`Δt` 用 `ProcessInfo.processInfo.systemUptime`（单调）。
- **守卫**：
  - 首采样 `Δt=0` → 速率 0；
  - 接口中途出现/计数器回退 → `Δ = max(cur - prev, 0)`；
  - 接口消失 → 从其 prev 表移除，重现时以当前值重建基线（首帧速率 0）。
- **滚动窗口**：每方向保留最近 **60** 个采样（sparkline + 峰值追踪），与 Python 版 `--history 60` 对齐。
- **峰值**：运行期 `max`，随采样更新。
- **输出**：`Snapshot` 结构体（见下），每次 `update()` 发布到 `@Published snapshot` 驱动 UI。

```swift
struct InterfaceStats {
    let name: String
    let rxRate, txRate: Double   // bytes/s
    let rxTotal, txTotal: UInt64 // 自开机累计
    var totalRate: Double { rxRate + txRate }
}

struct Snapshot {
    let timestamp: Date
    let uptime: TimeInterval      // 监控已运行秒数
    let sampleCount: Int
    let rxRate, txRate: Double
    let rxTotal, txTotal: UInt64
    let rxPeak, txPeak: Double
    let rxHistory, txHistory: [Double]
    let rxDelta, txDelta: UInt64  // 本帧新增字节 → 喂给 Ledger
    let interfaces: [InterfaceStats]
}
```

- **定时器**：`Timer.scheduledTimer`（主 runloop），间隔 = `Settings.interval`。改间隔/暂停/恢复时 `invalidate()` 重建。回调在主线程，`@Published` 更新安全；**不标注 `@MainActor`**（Swift 5 最小并发下最省心）。

### 2.2 统计口径（落实「仅物理接口」）

- 菜单栏文本 + 面板下载/上传卡片 = **所有运行中物理接口之和**。
- `utun*` 等虚拟接口**完全排除**（其流量已计入底层 `en*`，不重不漏）。
- 面板每接口明细表逐行列出被监控的物理接口。

### 2.3 累计流量（`TrafficLedger`）

| 档位 | 来源 | 持久化 |
| --- | --- | --- |
| 会话（session） | 累加每帧 `rxDelta/txDelta`（内存） | 否 |
| 今日（today） | 同上累加，按自然日归档 | 是（UserDefaults） |
| 开机（boot） | 直接读被监控接口的 `rxTotal/txTotal` | 否（读内核） |

- 今日持久化 keys：`ns.ledger.day`（`yyyy-MM-dd`）、`ns.ledger.rx`、`ns.ledger.tx`（`Int`，64 位足够）。
- 每次记录前 `rollIfNeeded()`：日期变了就清零今日计数。
- 提供 `resetToday()`（F8 的「可重置」）。

## 3. 设置模型（`Settings`，UserDefaults）

| key | 类型 | 默认 | 对应需求 |
| --- | --- | --- | --- |
| `ns.interval` | Double | 1.0 | F4 |
| `ns.paused` | Bool | false | F11 |
| `ns.interfaces` | [String] | []（空=自动） | F3 |
| `ns.thresholdEnabled` | Bool | false | F10 |
| `ns.thresholdMBps` | Double | 50 | F10 |

- **Launch at Login（F9）不落 UserDefaults**：直接查 `SMAppService.mainApp.status`，开/关调 `register()/unregister()`，UI 反映真实系统状态。
- 单位固定 MB/s（F5），**无设置项**。

## 4. 功能 → 实现映射（F1–F11）

| # | 实现位置 | 做法 |
| --- | --- | --- |
| F1 | `NetStatusApp` + `NetworkMonitor.formattedSpeed` | `MenuBarExtra { panel } label: { Text(monitor.menuBarTitle) }`；`menuBarTitle` 为计算属性，读 `@Published snapshot`/`paused` 以触发刷新 |
| F2 | `NetworkMonitor` | 每帧重新 `getifaddrs` + 物理过滤，自动跟随插拔 |
| F3 | `SettingsView` | 接口复选列表；取消全部 → `ns.interfaces=[]` → 自动模式 |
| F4 | `SettingsView` | Segmented Picker（0.5/1/2/5s）→ 改 `interval` → 重建 Timer |
| F5 | `Formatting` | 仅字节口径；`formatRate` 自适应 B/KB/MB/GB |
| F6 | `StatusPanelView` | 底部 Quit 按钮 → `NSApp.terminate(nil)` |
| F7 | `StatusPanelView` | 头部 + 双卡片 + 接口表（见 §5 草图）；`.menuBarExtraStyle(.window)` |
| F8 | `TrafficLedger` + 面板 | 会话/今日/开机三档；今日带 Reset 按钮 |
| F9 | `SettingsView` + `SMAppService` | Toggle 绑定 `launchAtLogin`，反映真实状态 |
| F10 | `Notifier` + `SettingsView` | 启用时申请通知权限；`max(rx,tx) ≥ threshold` 触发；60s 节流；权限被拒显示提示 |
| F11 | `NetworkMonitor.togglePause` + 面板按钮 | 暂停 `invalidate` Timer，菜单栏显示 `⏸` |

## 5. UI 设计（原生 macOS 风格，参考 oMLX）

> 决策：**不复用** Python 版的终端块字符样式（`█░`/`▁▂▃`、ASCII 边框、Table.grid）。全部使用 SwiftUI 原生控件 + SF Symbols + 系统字体，追求 oMLX 式的简洁。

### 5.1 设计语言

| 元素 | 做法 |
| --- | --- |
| 菜单栏 | SF Symbol `arrow.down` / `arrow.up` + SF Mono 速率文本；文本放在**定宽槽位**内右对齐（槽宽按最宽字符串实测），速率变化时菜单栏宽度恒定 |
| 容器 | `MenuBarExtra(...).menuBarExtraStyle(.window)`，系统自带毛玻璃/圆角容器，**不自绘边框** |
| 卡片 | 圆角矩形（`RoundedRectangle` 8pt）+ 轻微分隔，行式「label — value」排版（oMLX 风格：主行 label + 次行 sublabel，secondary 颜色） |
| 速率进度 | SwiftUI `Gauge`（linear 样式，tint 随方向：cyan/green），比例 = `rate / max(peak, rate, 1)` |
| sparkline | 自绘 `Canvas` 折线/面积图（SwiftUI `Charts` 在 macOS 13 上 API 太旧，Canvas ~15 行搞定且零依赖） |
| 数字格式 | `Measurement`/`ByteCountFormatStyle`（系统本地化，自动 MB/s），不用手工 `%.1fM` |
| 设置 | 系统设置式表单：`Picker`（segmented）、`Toggle`、`List`，行 = 标题 + 灰色副标题 |
| 颜色 | 下载 `Color.cyan`、上传 `Color.green`、暂停 `Color.secondary`；其余交给系统主题 |

### 5.2 面板布局（StatusPanelView，宽约 340pt，纵向紧凑）

```
  NetStatus                              ⚙  ⟳
  en0 · MacBook-Pro · 00:01:23

  ↓  Download                    12.3 MB/s
     Gauge ▓▓▓▓▓▓░░░░░░░░   peak 45.2 MB/s
     Canvas sparkline ▁▂▄▆█▇▅
  ↑  Upload                       1.9 MB/s
     Gauge ▓▓▓░░░░░░░░░░░   peak  8.9 MB/s
     Canvas sparkline ▁▁▂▁▃▂▁▁

  en0                12.3 ↓  1.9 ↑      1.1 GB / 340 MB
  ───────────────────────────────────────────
  Today    ↓ 5.2 GB   ↑ 1.3 GB   (Reset)
  Boot     ↓ 19.0 GB  ↑ 7.7 GB
  ───────────────────────────────────────────
  [Pause]            [Settings…]   [Quit]
```

- 全部为 SwiftUI 原生组件：`VStack` + 自绘卡片 `View` + `Gauge` + `Canvas` + `Toggle`/`Picker`。
- 暂停时菜单栏 label 换成 `pause.fill` SF Symbol。

## 6. 菜单栏格式（F1）

```
label =
  paused            → Image(systemName: "pause.fill")
  snapshot == nil   → Image(systemName: "network")
  otherwise         → HStack: arrow.down(SF Symbol)
                      + 速率槽位(rx) + arrow.up(SF Symbol)
                      + 速率槽位(tx)
```

**速率槽位：定宽 → 菜单栏宽度与速率无关**

- 文本取**自然长度**：`2.0 KB` / `12.3 MB` / `999.9 MB`，**不补零**（不写成 `002.0 KB`）。
- 每个速率画在一个**定宽槽位**内（`MenuBarLabel.slotWidth`）：槽宽按最宽可能的字符串
  `999.9 MB`（8 个等宽字符）实测字体得到，文本在槽内**右对齐**。
  → 单位列（KB/MB/GB）始终对齐，菜单栏项的宽度不随速率变化，速率怎么跳菜单栏都不重排。
- 字体用 SF Mono（`NSFont.monospacedSystemFont`）：数字、小数点、空格、单位字母共用同一
  advance 宽度，列才能严格对齐（SwiftUI 的 `.system(design:.monospaced)` 等宽效果等价，
  但用 NSFont 显式指定可保证实测槽宽与实际渲染完全一致）。
- **单位提升阈值用 999.95 而非 1000**：否则 999.95–1000 KB 会被四舍五入成 `1000.0`
  （6 个字符）而撑破 8 字符槽位。单位统一两位：KB / MB / GB / TB / PB。
- 槽位宽度随系统菜单栏字号（辅助功能设置）实测，字体大小变化时自动跟随。

## 7. 构建与打包（`build.sh`）

```bash
swift build -c release
APP=build/NetStatus.app
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/NetStatus "$APP/Contents/MacOS/"
cp Info.plist "$APP/Contents/"
codesign --force --sign "${SIGN_IDENTITY:--}" "$APP"   # 默认 ad-hoc(-)
```

`Info.plist` 关键字段：

| key | 值 | 说明 |
| --- | --- | --- |
| `CFBundleIdentifier` | `com.netstatus.menubar`（占位） | **分发前需改为自有域名 ID** |
| `CFBundleName` / `CFBundleExecutable` | `NetStatus` | |
| `CFBundleShortVersionString` | `0.1.0` | |
| `LSUIElement` | `true` | 后台 Agent，不占 Dock |
| `LSMinimumSystemVersion` | `13.0` | |

## 8. 分发（自用 + 对外）

- **自用**：ad-hoc 签名（`-`），本地 `open build/NetStatus.app` 即可。
- **对外分发**（消除 Gatekeeper 拦截）：
  1. `SIGN_IDENTITY="Developer ID Application: YourName (TEAMID)" ./build.sh`，并加 `--options runtime --timestamp`（hardened runtime）；
  2. `xcrun notarytool submit build/NetStatus.app --keychain-profile <profile> --wait`；
  3. `xcrun stapler staple build/NetStatus.app`。
- 未公证的 ad-hoc 包发给别人：首次需「右键 → 打开」。README 会写明。

## 9. 里程碑

| 阶段 | 内容 | 覆盖需求 | 产出/验证 |
| --- | --- | --- | --- |
| M1 骨架 | SPM 工程 + 采样引擎 + 菜单栏 Label（SF Symbol+数字）+ 基础面板 + Quit | F1,F2,F5,F6 | ✅ 完成：`swift build` 通过；`.app` 启动，菜单栏出现 SF Symbol + 数字 |
| M2 面板 | 原生卡片 + Gauge + Canvas sparkline + 接口列表 + 三档累计 + Reset | F7,F8 | ✅ 完成：今日计数已验证跨重启保留（defaults 可读） |
| M3 设置与集成 | 接口选择/刷新间隔/暂停/开机自启/阈值通知 | F3,F4,F9,F10,F11 | ✅ 完成：构建+运行验证；UI 交互需人工走查 |
| M4 打包分发 | build.sh + Info.plist + 签名/公证脚本 + README | — | build.sh 已有；README 待写 |
| M5 打磨 | 睡眠唤醒/插拔边界、暂停标识、细节对齐 Python 版 | N5 | 待做 |

## 10. 验证计划

1. `swift build` 零错误零警告。
2. `./build.sh && open build/NetStatus.app` → 菜单栏出现 SF Symbol 箭头 + 速率数字。
3. **交叉验证**：同时跑 Python `netstatus list`，对比两者速率/累计值应一致（同一内核计数器）。
4. 功能走查：暂停/恢复、切接口、改间隔、开机自启开关、阈值通知（用 `curl`/`iperf3` 制造流量）。
5. 边界：睡眠唤醒后、Wi-Fi 切换后速率无负值/异常尖峰。

## 11. 风险与坑（实施时注意）

- `@main` 不可在 `main.swift`（已规避，入口叫 `NetStatusApp.swift`）。
- CLT 无 Xcode → 无 SwiftUI 预览、无 `xcodebuild`；用 SPM + 脚本，功能不受影响。
- `SMAppService` 需要真实 `.app` bundle 才生效，`swift run` 裸跑无效 → 测试一律用构建出的 `.app`。
- 通知需用户授权；被拒时 UI 给提示而非静默失败。
- `getifaddrs` 务必 `freeifaddrs`（`defer`）。
- Swift 6.4 编译器 + tools-version 5.9 → Swift 5 语言模式；避免 `@MainActor`/`@Sendable` 标注，Timer 主 runloop 回调天然在主线程。
- 今日累计用 `Int`（64 位）存 UserDefaults，日流量远不会溢出。
- `Charts` 框架在 macOS 13 上 API 陈旧且菜单栏窗口内表现不稳 → sparkline 用 `Canvas` 自绘（零依赖、可控）。
- **CLT 无 SwiftUI 宏插件**：`@State`/`@Binding` 在新 SDK 中是宏，CommandLineTools 下编译报「external macro implementation … not found」→ 全部改用属性包装器（`@StateObject`/`@ObservedObject` + 自写 `Binding`）。
- `UNAuthorizationStatus` 在 macOS 上没有 `.restricted` 成员，switch 只列 `.denied`。
- 交叉验证结果：Swift `getifaddrs` 与 Python `psutil` 读到的 en0 累计一致（3.1 GB / 1.2 GB，2026-12-14）。
- **菜单栏定宽靠槽位，不靠补零**：`%05.1f` 补零（`002.0 KB`）不符合阅读预期，且在 999.95→1000 KB 的舍入边界会变成 6 字符（`1000.0`）把菜单栏撑宽一格。改为「自然长度文本 + 定宽槽位右对齐」后实测宽度恒定 169pt（2026-12-14）。

## 12. 待确认的小问题（不阻塞 M1，可边做边定）

1. App 显示名用 **NetStatus** 可以吗？分发用的 `CFBundleIdentifier` 想绑哪个域名？
2. 阈值通知按「下载/上传取较大值」判断（默认），还是只盯下载？
3. 面板里是否需要「开机自累计」也展示（默认展示，放在接口表下方）？
