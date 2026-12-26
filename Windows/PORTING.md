# Windows 原生实现与源码索引

[交接入口](README.md) · [交互和画面](PRODUCT.md) · [验收](ACCEPTANCE.md)

## 第一轮怎么做

建议用 C# 和 .NET 10。WPF 负责托盘浮卡及桌宠显示，少量 Win32 代码处理窗口、命中和托盘。先证明另一款应用能穿过透明区收到鼠标事件，再投入逐帧移植。现有 [Xcode 目标](../project.yml) 仅覆盖 Apple 平台，Swift 和 AppKit 文件用来查规则和复现案例，无需在 Windows 上构建它们。

1. **先验证窗口。** 用 [透明空杯图](../docs/screenshots/companion/coffee/idle.png) 直接作为 WPF 资源，保留原图和 alpha。让托盘支持切换穿透、显示、退出。在测试桌面验证 W01–W04。
2. **再接核心。** 将计时、结算、命中换算放进不依赖窗口的类库，注入时钟与存储。用 [专注](fixtures/focus.json) 和 [命中](fixtures/hit-tests.json) 样例写测试。托盘和桌宠订阅同一个会话快照。
3. **补齐体验。** 以当前帧绘制栗子、空杯与四格杯碟。支持触摸回应、任务可空、暂停恢复、提前结束和异常恢复。跑完 W05–W10，交付本地试用目录和 ZIP。完整冲泡、日历、外接服务留到后续。

## 建项与复跑

仅用于首次建项。先在仓库根目录检查 [分支和 SDK](README.md)。进入 `Windows` 后，确认没有已有工程再运行。已有实现直接用它的项目路径，忽略下面的创建步骤。示例基于 [.NET SDK 模板](https://learn.microsoft.com/en-us/dotnet/core/tools/dotnet-new-sdk-templates)、[SDK 版本选择](https://learn.microsoft.com/en-us/dotnet/core/tools/global-json) 和 [项目引用](https://learn.microsoft.com/en-us/dotnet/core/tools/dotnet-reference-add)。

```powershell
Set-Location Windows
dotnet new globaljson --sdk-version 10.0.100 --roll-forward latestFeature
dotnet --version
dotnet new classlib -n FocusGarden.Core -o src/FocusGarden.Core --no-restore
dotnet new wpf -n FocusGarden.Windows -o src/FocusGarden.Windows --no-restore
dotnet new xunit -n FocusGarden.Tests -o tests/FocusGarden.Tests --no-restore
dotnet reference add src/FocusGarden.Core/FocusGarden.Core.csproj --project src/FocusGarden.Windows/FocusGarden.Windows.csproj
dotnet reference add src/FocusGarden.Core/FocusGarden.Core.csproj --project tests/FocusGarden.Tests/FocusGarden.Tests.csproj
```

在 `Windows/` 下复跑以下命令。用真实用例替换模板自带的空测试。第一次运行让 SDK 还原依赖。分发包的目标架构先按 x64，其他架构单独验证。

```powershell
dotnet build src/FocusGarden.Windows/FocusGarden.Windows.csproj -c Release
dotnet test tests/FocusGarden.Tests/FocusGarden.Tests.csproj -c Release
dotnet publish src/FocusGarden.Windows/FocusGarden.Windows.csproj -c Release -r win-x64 --self-contained true -o artifacts/win-x64
```

[dotnet publish](https://learn.microsoft.com/en-us/dotnet/core/tools/dotnet-publish) 在此只产生本地文件。用空的输出目录避免混入旧文件，将目录内全部依赖一起打包。在独立目录解压验证后记录 ZIP 的 `Get-FileHash -Algorithm SHA256` 结果。命令是给 Windows 端执行的建议，实际结果写入 [接续记录](STATUS.md)。

## 窗口实现的四个风险

**焦点。** 桌宠和被动气泡使用独立的非激活窗口。WPF 从 `WindowStyle=None`、`AllowsTransparency=True`、透明背景、`ShowActivated=False`、`ShowInTaskbar=False` 开始。创建 HWND 后评估 `WS_EX_NOACTIVATE`，处理 `WM_MOUSEACTIVATE` 时用 `MA_NOACTIVATE` 保留点击，移动或调层级时带 `SWP_NOACTIVATE`。普通应用上方可见即可，不反复抢前台。托盘浮卡单独处理键盘访问和主动输入。[WPF 透明窗口](https://learn.microsoft.com/en-us/dotnet/api/system.windows.window.allowstransparency) · [窗口扩展样式](https://learn.microsoft.com/en-us/windows/win32/winmsg/extended-window-styles) · [鼠标激活](https://learn.microsoft.com/en-us/windows/win32/inputdev/wm-mouseactivate) · [定位参数](https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-setwindowpos)

**穿透。** 在分层窗口中验证零 alpha 像素能把点击交给下层应用。全局穿透时可验证分层窗口配合 `WS_EX_TRANSPARENT` 的效果。保留原样式，关闭时恢复。若天空或文字单独绘制，装饰层应整体穿透。仅关闭 WPF 控件的命中不足以证明跨进程穿透，`HTTRANSPARENT` 的消息转交受同线程限制。最终以另一进程的实际点击计数验收。[分层窗口](https://learn.microsoft.com/en-us/windows/win32/winmsg/window-features) · [WM_NCHITTEST](https://learn.microsoft.com/en-us/windows/win32/inputdev/wm-nchittest)

**坐标。** 先把屏幕像素和 WPF 逻辑单位转成同一单位。令视图宽高为 `w,h`，比例 `s = min(w/125, h/72)`。减去左右和上下各自的居中留白，再除以 `s`、向下取整。落在网格外或当前交互帧 alpha 为零的点直接穿透。把有效格点加上 `(10,55)` 后按 `PetMetrics.isCup` 判断是否点到杯子。拖动距离达到 4 个逻辑单位后只处理移动。位置用当前屏幕工作区保存，支持负坐标、屏幕拔除和 [DPI 变化](https://learn.microsoft.com/en-us/windows/win32/hidpi/wm-dpichanged)，避免二次缩放。首版只固定在当前桌面。

**托盘和生命周期。** 建议以常驻应用管理唯一托盘图标和浮卡，关闭浮卡不结束进程。处理 Explorer 重建通知区域后的图标恢复。用户选择退出时释放定时器、消息订阅和图标。桌宠隐藏或穿透时仍可用托盘恢复。参照 [Windows 通知区域](https://learn.microsoft.com/en-us/windows/win32/shell/notification-area)。

## 状态和存储

- 每一轮有唯一 ID。持久化开始时刻、时钟锚点、计划时长、暂停区间、阶段、任务、手记和结束时刻。保存显示偏好时不要改写会话。用独立本地目录存储正式与测试数据，建议测试目录由测试进程创建并注入。
- 同次系统启动使用含睡眠时间、可校验的单调时间差。UI 刷新只读状态。无法证明跨启动间隔时保留最近可靠进度并提示，避免用回拨的墙钟推算。休眠、系统重启和重开进程分别验证。咖啡按现实时间单独计算。
- 倒计时的有效时长为 `clamp(当前逻辑时间 − 开始 − 暂停总长, 0, 时长)`。剩余秒向上取整，计入秒向下取整。到点待保存时最多三格，成功写入后才亮第四格。写入用事务或原子替换，按轮次 ID 去重。保存失败时保留待保存状态与原数据，避免紧密重试。
- 首轮只用本机隔离存储。后续任务来源统一成可替换的适配器，先喂合成事件。不要照抄 Mac 的 XPC、客户端内部文件路径、订阅调用或权限钩子。手机同步另做版本协商与兼容测试。

## 从现有代码查哪条规则

| 想查的内容 | 现有实现 | 可移植的测试思路 |
| --- | --- | --- |
| 启动、爪印与唯一浮卡 | [GardenApp](../App/GardenApp.swift)、[BrewMenu](../App/BrewMenu.swift)、[MacStartup](../App/MacStartup.swift) | [菜单渲染](../Tests/menu_render.swift) |
| 桌宠窗口、拖动、透明区与屏幕 | [DesktopCompanion](../App/DesktopCompanion.swift) 的 `PetMetrics`、`PetHost`、`CompanionWindow` 与 [PetDisplayScope](../App/PetDisplayScope.swift) | [两次进程启动和位置](../Tests/companion_window.swift) |
| 栗子像素与杯碟 | [StudioArt](../App/StudioArt.swift) 中的 `Pixels.cat`、`coffee`、`PetPicture.draw`，[BrewStyle](../App/BrewStyle.swift) 中的 `BrewFrame` 与 `BrewProgress` | [帧、杯柄、进度](../Tests/brew_acceptance.swift) |
| 时钟与保存 | [Clock](../Shared/Clock.swift)、[FocusSession](../Shared/Model.swift)、[Studio](../Shared/Studio.swift) 中的 `quickStart`、`finish`、`settleDueSessions` | [校时与休眠](../Tests/clock_acceptance.swift)、[首次专注和落盘失败](../Tests/companion30_acceptance.swift) |
| 计时操作、休息、咖啡和爪印 | [QuickFocus](../App/QuickFocus.swift)、[CoffeeBreak](../App/CoffeeBreak.swift)、[DeskCoffee](../App/DeskCoffee.swift)、[PawBook](../App/PawBook.swift) | [休息](../Tests/break_acceptance.swift)、[跨日统计](../docs/daily-paws.md) |
| 等待、气泡与未读 | [TaskDesk](../App/TaskDesk.swift)、[DeskBubble](../App/DeskBubble.swift)、[ActivityFeed](../App/LiveInbox.swift)、[WaitGate](../App/WaitingIdeas.swift)、[WaitingGuide](../App/WaitingGuide.swift) | [桌面任务](../Tests/task_desk.swift)、[报信](../Tests/auto_alerts.swift) |
| 可选系统适配 | [任务来源](../MacStatus/StatusAPI.swift)、[环境](../App/PetEnvironment.swift)、[天气](../App/LocalWeather.swift)、[附近同步](../Shared/NearbySync.swift) | [来源](../Tests/auto_sources.swift)、[局域网](../Tests/nearby.swift) |

这些 Swift 测试用于提取输入和预期。Windows 交付需要自己的自动化结果和真实桌面观察。
