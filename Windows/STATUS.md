# Windows 接续记录

**下一步**　在专用 Windows 11 桌面补做 [W01–W04 和 W07、W09](ACCEPTANCE.md) 中的物理交互。重点复核实体键鼠、中文输入法、Win+B、读屏、多屏及系统缩放、Explorer 重启和真实睡眠。原机正有人工作时，先约定测试时段。

## Windows 1.4.0 · 2026-12-26

- 从 `windows/mvp` 的 `ebd1e72` 接续。Windows 11 x64，单屏 1920 × 1080，工作区 1920 × 1032，96 DPI。.NET SDK 10.0.405，Desktop Runtime 10.0.16。工程只涉及 `Windows/`。
- [本地试用](TRIAL.txt) 使用自包含、未签名的 `FocusGarden-Windows-1.4.0-win-x64.zip`，70,457,485 字节。SHA-256 为 `21C8F5971C394B35EE25C8CFCD48931CE88321E786DB15D6F580FCC53C8FEBED`。该值对应本轮原包，重新打包的 ZIP 时间戳可能不同。
- 完整解压后运行 `FocusGarden-Windows-1.4.0/FocusGarden.Windows.exe`。旧版先退出并备份，按试用指南复制 `Data`。本地 JSON 格式、单实例标识和桌宠像素命中逻辑沿用 0.1.1。
- 本地复核目录 `review/` 只含 ZIP、同名 `.zip.sha256` 和三张隔离样例图 `home-zh.png`、`more-zh.png`、`focus-zh.png`。截图分别为 748 × 504、748 × 492、748 × 764，来自发布程序集的 WPF 内容渲染，不包含用户桌面。分支不含二进制交付物、个人资料或测试日志。

## 体验与范围

左键爪印打开首页，可直接开始 25 分钟，按需填写任务或改单轮时长。专注时同一页显示时间、暂停或继续、结束和可选手记。提前结束需确认。收起不暂停。右键爪印打开短菜单，右键栗子进入桌面设置。隐藏和点击穿透分别恢复，找回位置保留缩放与点击偏好。

「更多」分为我的记录、栗子和桌面、设置。Esc 逐级返回。我的记录显示最近五轮。今日分钟数按本地日期切分已保存的专注秒数，扣除暂停，汇总后取整。设置中可切换语言、减少动态效果、退出。计时中退出有先暂停、取消和继续计时退出三种选择，存在未保存内容时提示风险。M1 仍为离线使用，未扩展到咖啡冲泡、爪印奖励、AI 或外部服务。

## 验收实测

Release 和测试器构建均为 0 错误、0 警告。xUnit 53/53 通过。交互测试在未切换到前台的独立 Win32 桌面中运行，使用测试进程自己的窗口消息、UI Automation 和虚构数据。独立桌面没有 Explorer，托盘用回调测试。以下「通过」仅针对所列条件。

| 项目 | 通过的检查 | 未测或限制 |
| --- | --- | --- |
| W01 启动 | ZIP 解压版双开保留原实例，无启动浮卡。独立编辑器在启动、摸猫、拖动后焦点和插入点不变，连续写入 abcd | 物理键鼠、输入法和实际前台应用 |
| W02 点穿 | 跨进程按钮普通模式点杯柄孔、猫、杯、透明角累计 2 次，穿透模式再点累计 6 次。从爪印恢复点击 | 实体点击 |
| W03 移动 | 拖动并重开恢复位置。2.3 倍显示与找回不改变穿透。100%、125%、150% 逐像素光栅与命中一致，覆盖负坐标换算 | 物理多屏、热插拔和系统 DPI 切换 |
| W04 托盘 | 左右键回调、栗子右键直达、隐藏及恢复、Esc 逐级返回、设置退出、二次启动。快捷菜单停留至到点不会误开新一轮 | 真实通知区、Win+B、Explorer 重启和虚拟桌面 |
| W05 计时 | 真实 1 分钟中隐藏、收起、恢复，到点不弹卡。记录恰为 60 秒且仅一笔。含自动化调用共观察 62.21 秒。再开默认 25 分钟 | 长时间实跑 |
| W06 暂停 | 假时钟暂停两次重开，跨 90,000 秒后继续，按 19 秒结算。ZIP 实测提前结束取消与确认、退出继续计时、先暂停再退出、重开排除暂停时间 | 系统断电 |
| W07 时钟 | 假时钟覆盖墙钟跳变、睡眠越过截止、启动标识改变。今日统计覆盖跨午夜、暂停及 23/25 小时日 | 真机睡眠、锁屏、重启 |
| W08 落盘 | 读取损坏资料库时两份原件不变。恢复后保留手记。开始、结算、设置写入失败分别重试，不误开、不重复结算。暂停写入失败后保留请求和手记 | 实际磁盘写满以故障注入替代 |
| W09 可用性 | 中英文、控件名称、焦点提示、减少动态、无效时长保留并提示、退出风险确认。资源见下表 | 屏幕阅读器、实体键盘全流程、长时趋势 |
| W10 交付 | 中文含空格的新目录解压，加载包内 coreclr.dll。270 个条目逐个 SHA-256 比对发布目录一致。检查文件类型、调试符号、本地路径与常见凭据标记，未见 Data、日志、PDB 或开发凭据 | 未签名，未验证其他电脑或 Windows 版本 |

**跨版本实跑**　用 0.1.1 和 1.4.0 各自的干净 ZIP 解压副本。旧版通过 UI Automation 切换英文、填写样例任务与手记、暂停退出。复制这两个测试 JSON 后新版恢复英文和暂停轮次，提前结束后仅一条记录，标识、任务、手记和有效时间与旧版一致。

**画面对照**　Mac 空闲参考图的 2,150 个可见格中心中，2,142 个颜色一致，8 个有差异。头像用同一蜜糖色虎斑配色。其余截图可运行下方 `ui` 生成，包括无效时长、暂停、英文确认、记录、桌面设置、重试与退出。

## 复跑命令

在 Windows 目录、.NET 10 SDK 环境下执行。每次用新目录，避免覆盖旧包或资料库。运行 `typing`、`package` 和 `upgrade` 前须确认本会话中没有运行中的试用实例。下列命令不使用当前桌面上的真实托盘图标。

```powershell
$ErrorActionPreference = "Stop"
$run = Join-Path (Get-Location) ("artifacts\check-" + [Guid]::NewGuid().ToString("N"))
$pkg = "FocusGarden-Windows-1.4.0"
.\Build-Trial.ps1 -Output $run
# 构建脚本依次运行 dotnet build、dotnet test tests/FocusGarden.Tests -c Release
# 以及 dotnet publish -c Release -r win-x64 --self-contained true 并关闭调试符号
$zip = "$run\$pkg-win-x64.zip"
if ((Get-FileHash -LiteralPath $zip).Hash -ne ((Get-Content "$zip.sha256") -split ' ')[0]) {
    throw "ZIP checksum mismatch"
}
dotnet build tests/FocusGarden.DesktopTests -c Release -o "$run\driver"
if ($LASTEXITCODE) { throw "Driver build failed" }
$driver = "$run\driver\FocusGarden.DesktopTests.dll"
foreach ($lib in "FocusGarden.Core.dll","FocusGarden.Windows.dll") {
    Copy-Item -LiteralPath "$run\$pkg\$lib" -Destination "$run\driver"
}
foreach ($test in "ui","recovery","resources") {
    dotnet $driver $test "$run\$test"
    if ($LASTEXITCODE) { throw "$test failed" }
}
foreach ($test in "typing","package") {
    $target = "$run\中文 试用 $test"
    Expand-Archive -LiteralPath $zip -DestinationPath $target
    dotnet $driver $test "$run\$test" "$target\$pkg\FocusGarden.Windows.exe"
    if ($LASTEXITCODE) { throw "$test failed" }
}
```

可选的旧版兼容回归使用原始 0.1.1 ZIP。将 `$legacyZip` 指向其本地文件，接续上面的变量执行。

```powershell
if ((Get-FileHash -LiteralPath $legacyZip).Hash -ne "5A7B78F483C60A7AB9C477918DF56875DDD8080D32C461294DE45EE7B61DFEB3") {
    throw "Unexpected legacy ZIP"
}
Expand-Archive -LiteralPath $legacyZip -DestinationPath "$run\old"
Expand-Archive -LiteralPath $zip -DestinationPath "$run\new"
$oldExe = "$run\old\FocusGarden-Windows-M1\FocusGarden.Windows.exe"
$newExe = "$run\new\$pkg\FocusGarden.Windows.exe"
dotnet $driver upgrade "$run\upgrade" $oldExe $newExe
if ($LASTEXITCODE) { throw "Upgrade failed" }
```

## W09 资源样本

使用发布程序集，三个独立桌面同时运行，每 30 秒采样，持续约 5 分钟。软件渲染、默认大小、浮卡关闭、无 Explorer。CPU 为进程累计增量折算为单逻辑核平均占比。工作集和句柄按起点、峰值、终点列示。

| 状态 | CPU 增量 | 单核均值 | 工作集 MiB | 句柄 |
| --- | --- | --- | --- | --- |
| 可见空闲 | 688 ms | 0.23% | 66.82 / 81.25 / 71.58 | 388 / 401 / 387 |
| 可见专注 | 781 ms | 0.26% | 69.84 / 85.00 / 76.98 | 394 / 413 / 401 |
| 隐藏空闲 | 312 ms | 0.10% | 69.07 / 73.49 / 67.85 | 396 / 407 / 395 |

三组工作集和句柄均从峰值回落，隐藏组开始与结束时动画定时器均已停止。五分钟采样无法判断长期趋势。后续在真实 Explorer 和不同显示配置下观察。
