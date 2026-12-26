# Windows 接续记录

**下一步 · 补 M1 物理交互验收。** 在专用 Windows 11 测试桌面，用 [W01–W04](ACCEPTANCE.md) 复核实体键鼠与 Win+B 找回。随后补测物理多屏、125% / 150% DPI、Explorer 重启、实际睡眠与跨启动。需要使用工作中的桌面时先和用户约定时段。

| 项目 | 2026-12-26 本地状态 |
| --- | --- |
| 基线 | `origin/main` 与本地 `main` 均为 `6581f7b`，Mac 参考 `ba94503`。完整历史已拉取 |
| 被测版本 | `windows/mvp`。M1 0.1.1 的本地构建标记为 `904ef4d`，仅代码、项目资源、测试和说明进入版本库。试用包只在本地，未签名 |
| 主机 | Windows 11 10.0.26300 x64，单屏 1920 × 1080，工作区 1920 × 1032，96 DPI。Git 2.56.1.windows.2，.NET SDK 10.0.405，Desktop Runtime 10.0.16 |
| 工程 | `src/FocusGarden.Core` 负责时钟、存储、像素和命中。WPF 浮卡及气泡与 Win32 分层窗口和托盘在 `src/FocusGarden.Windows` |
| 试用 | [启动与清理](TRIAL.txt)。整目录解压，启动 `FocusGarden.Windows.exe`。数据在程序旁的 `Data`，退出后可整体备份 |
| 范围 | M1 桌宠、托盘、离线倒计时。未接入 M2 咖啡、相片、成长、爪印统计、手动等待或 M3 外部服务 |

## 本地产物

从仓库根目录定位，交付目录与仓库同级。ZIP 包含单一顶层目录，内含运行时和说明。压缩前检查了个人数据、日志、调试文件和签名材料。解压后逐个比对 270 个文件的 SHA-256，全部一致。

- 直接运行 `../artifacts/M1-0.1.1/FocusGarden-Windows-M1/FocusGarden.Windows.exe`
- 整包 `../artifacts/M1-0.1.1/FocusGarden-Windows-M1-win-x64.zip`，70,448,019 字节
- SHA-256 为 `5A7B78F483C60A7AB9C477918DF56875DDD8080D32C461294DE45EE7B61DFEB3`，旁边有同名 `.sha256`

0.1.1 增加了启动前的资料库检查。损坏的暂停区间曾导致启动失败，重复轮次会虚增总时长。现在会阻止写入并提示恢复。测试验证了原文件与备份在失败重试后均未改变，恢复有效备份后能继续原暂停轮次且保留手记。

## 复跑

本机在仓库根目录执行 `. ..\Development.ps1` 即可进入 Windows 工程。此脚本仅为当前 PowerShell 设置同级便携 Git、SDK、临时目录及缓存。其他机器准备 .NET 10 x64 SDK 后进入 `Windows/` 即可。每次使用新的输出目录，避免覆盖先前的试用数据。

```powershell
# 从 Windows 目录执行。脚本依次执行以下构建、测试、自包含发布，并打包及计算校验值。
# dotnet build src/FocusGarden.Windows/FocusGarden.Windows.csproj -c Release
# dotnet test tests/FocusGarden.Tests -c Release --logger "trx;LogFileName=core.trx" --results-directory artifacts/tests
# dotnet publish src/FocusGarden.Windows/FocusGarden.Windows.csproj -c Release -r win-x64 --self-contained true -p:DebugType=None -p:DebugSymbols=false -o <新目录>
$run = Join-Path (Get-Location) ("artifacts\check-" + [Guid]::NewGuid().ToString("N"))
.\Build-Trial.ps1 -Output $run
if ($LASTEXITCODE) { throw "Build failed" }
dotnet build tests/FocusGarden.DesktopTests -c Release
$driver = "tests\FocusGarden.DesktopTests\bin\Release\net10.0-windows\FocusGarden.DesktopTests.dll"
dotnet $driver ui "$run\ui"
dotnet $driver recovery "$run\recovery"
# 可选。当前 Windows 通知区会短暂出现一枚测试图标，不显示桌宠或浮卡。
dotnet $driver tray "$run\shell"
dotnet $driver resources "$run\resources"
$zip = "$run\FocusGarden-Windows-M1-win-x64.zip"
Get-FileHash -Algorithm SHA256 -LiteralPath $zip
foreach ($test in "package","typing") {
    $target = "$run\中文 试用 $test"
    Expand-Archive -LiteralPath $zip -DestinationPath $target
    dotnet $driver $test "$run\$test" "$target\FocusGarden-Windows-M1\FocusGarden.Windows.exe"
    if ($LASTEXITCODE) { throw "$test failed" }
}
```

Release 构建及测试器均为 0 错误、0 警告。xUnit 47/47 通过，含 11 条倒计时、24 组当前帧命中、3 组逐像素缩放及 9 项状态与落盘回归。发布目标 win-x64，自包含。在本地 ZIP 解压目录实测加载同目录的 coreclr.dll。

## M1 验收证据

下表的 **通过** 只针对列出的条件。除单独的通知区检查外，桌面自动化使用 CreateDesktop 新建从不切入前台的独立 Win32 桌面，所有测试均用虚构数据。测试器通过 WindowFromPoint 查询系统命中，再向所选测试窗口发送定向消息。WPF 使用离屏渲染和 UI Automation。独立桌面没有 Explorer，托盘控制通过传统通知回调模拟。另在真实 Explorer 注册、更新并移除图标，向自有窗口模拟三种 v4 回调，前后前台窗口一致。没有对用户桌面发送系统输入或抓屏。

证据路径相对 `Windows/artifacts/`，只存于本机。单元结果在 `tests/core.trx`，界面图、故障恢复和通知区日志在 `M1-review/{ui,recovery,shell}/`，成包验证记录在 `M1-0.1.1/{package,typing}/`。

| 编号 | 已通过的条件 | 未测条件 |
| --- | --- | --- |
| W01 | 两次启动保留同一实例，无启动卡。非激活响应为 MA_NOACTIVATE。独立编辑器在启动、摸猫和拖动后仍持有焦点，四个合成字符连续写入同一行 | 真实前台键入、任务栏目视检查、断网环境 |
| W02 | 不同进程的计数按钮在杯柄孔、猫、杯、透明角四次定向点击中增加 2 次。开启穿透后增加 4 次，浮卡可关闭穿透。另测冷热帧 24 个位置 | 实体鼠标在真实桌面的完整消息路由 |
| W03 | 100% 隔离桌面拖动、重开位置恢复、缩放和找回。单元覆盖负坐标映射、100/125/150% 光栅与命中一致性 | 实体副屏、混合 DPI 切换和拔屏 |
| W04 | 真实通知区图标注册、更新和移除通过，合成回调可达。隔离桌面验证唯一浮卡、Esc 路由事件、收卡、隐藏和恢复、退出进程。辅助技术勾选可写入设置 | 实体点击、Win+B、连点、Explorer 重启、切换应用和虚拟桌面 |
| W05 | 解压包无任务实际跑完 1 分钟，中间隐藏、收卡、重开和找回。仅一次 60 秒，结束时间精确截止，未自动打开卡，默认回到 25 分钟 | 真实桌面到点时连续打字及图标同步的目视复核 |
| W06 | 假时钟 12 秒暂停、两次重开、等待 90,000 秒后继续 7 秒，保存 19 秒。WPF 取消确认、手记保留。解压包实测计时中退出再开、暂停退出再开和取消再确认 | 真实物理键盘交互 |
| W07 | 假时钟回拨、快进、跨零、启动标识变化和重入均通过。同次启动以含睡眠的中断时间计，进度每 15 秒检查点保存。跨启动只保留可信进度并暂停提示 | 实际合盖、锁屏、睡眠、系统重启 |
| W08 | 注入到点写失败保留三格和原历史，重试两次只记一笔。离屏实际阻塞临时文件写入，确认出现等待保存，解除后重试成功，见 `pending-en.png` | 真实磁盘耗尽 |
| W09 | 中英文、1 与 1440 分钟、暂停、确认、减少动态效果、隐藏后动画停止。三个 5 分钟资源样本见下表 | 实体键盘全流程、读屏器朗读、长时间驻留 |
| W10 | 构建、测试、自包含打包、SHA-256 复核、中文与空格路径解压、重复 W01/W02/W05 自动化、进程退出均通过 | 其他干净机器及真实交互见上列，未签名 |

Mac 空闲图按 125 × 72 网格取各格中心颜色，双方可见格点并集为 2,150，2,142 格完全相同，8 格有差异。窗口使用同一帧的 ARGB 光栅和命中掩码。热气仅用于命中样例，未实现冲泡流程。

### W09 资源样本

以下为 0.1.0 基线。三个隔离进程并行，各以 30 秒间隔采样 300.1 秒。使用 Release、软件渲染、默认大小、不显示浮卡、无真实 Shell 图标。CPU 为进程累计增量折算单逻辑核占比。下表的工作集与句柄依次是起点、峰值和终点。

| 状态 | CPU 增量 | 单核均值 | 工作集 MiB | 句柄 |
| --- | --- | --- | --- | --- |
| 可见空闲 | 485 ms | 0.16% | 63.86 / 80.69 / 80.69 | 381 / 392 / 380 |
| 可见专注 | 672 ms | 0.22% | 66.92 / 84.82 / 84.82 | 387 / 408 / 394 |
| 隐藏空闲 | 234 ms | 0.08% | 66.26 / 69.16 / 69.16 | 389 / 400 / 388 |

`m1-perf/{idle,focus,hidden}.log` 留有逐次数据。工作集前期增加，后半段仍有小幅变化，句柄从峰值回落。5 分钟不足以判断长时内存趋势。后续在真实 Explorer 环境做长时观察。
