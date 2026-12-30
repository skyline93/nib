# Nib

常驻 macOS 状态栏的系统实时状态工具。CPU（E 核 / P 核）、GPU、内存、网络四项指标在状态栏里以「标签 + 竖条」实时显示，点击展开详情面板。

## 界面

**状态栏图标**（默认四项全开，可在设置里增减）：

| 标签 | 竖条含义 |
| --- | --- |
| CPU | 全部核心的使用率 |
| GPU | GPU 使用率 |
| MEM | 内存占用率 |
| NET | 两根细条：下载 / 上传速率占链路速率的比例 |

**弹出面板**（点击图标展开或收起，只显示设置里勾选的指标）：

- **CPU**：E 核、P 核使用率，60 秒曲线，热量状态、平均负载、运行时长
- **GPU**：GPU 使用率、GPU 内存占用
- **内存**：已锁定 / 活跃 / 已压缩 / 空闲
- **网络**：实时下载、上传速率与曲线，接口、IP 地址、链路速率，本次启动 / 今日流量、峰值

右键点击状态栏图标（或按住 Control 点击）弹出菜单：「设置…」打开独立的设置窗口，可以调整状态栏显示哪些指标、刷新间隔（0.5 / 1 / 2 / 5 秒）和开机自启；「退出 Nib」关闭 Nib。设置窗口里的改动立即生效，并同步到状态栏图标和弹出面板。

## 安装

需要 macOS 13 及以上，以及 Xcode 或 Command Line Tools。

```bash
./build.sh --release
cp -R build/Nib.app /Applications/
open /Applications/Nib.app
```

Nib 没有 Dock 图标，只在状态栏显示。在设置窗口里打开「开机自启」后，每次登录会自动运行。

## 资源占用

- 只用公开 API 直接读取内核计数（Mach、IOKit、getifaddrs、SystemConfiguration），不启动子进程，不开后台线程。
- 默认每秒采样一次，一次采样是几次系统调用。
- 状态栏图标只在数值变化到肉眼可见的程度时才重绘。
- 面板关闭时不创建任何 SwiftUI 视图，没有界面刷新开销。

## 开发

```bash
swift build                                         # 编译
swift test                                          # 单元测试（NibKit）
build/Nib.app/Contents/MacOS/Nib --sample --count 5 # 文本模式输出采样结果
```

- `Sources/NibKit`：采样、快照模型、格式化、偏好设置，不含界面，可单独测试
- `Sources/Nib`：状态栏图标、弹出面板、设置窗口、程序入口
- `Tests/NibKitTests`：采样与格式化的单元测试

## 致谢

CPU、GPU、内存的采样方法，以及状态栏图标和面板的视觉设计改编自 [omlx](https://github.com/jundot/omlx)（Apache-2.0）。
