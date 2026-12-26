# Windows 接续记录

**Windows 1.5.0 · 2026-12-26**　[下载与版本说明](https://github.com/Sealdot/focus-garden/releases/tag/v3.10.1) · [公开包 SHA-256](https://github.com/Sealdot/focus-garden/releases/download/v3.10.1/SHA256SUMS.txt)

**下一步**　在专用 Windows 桌面做实体键鼠、读屏、真实托盘、睡眠和多屏复核。若要验证真实 Codex 来源，请另行取得用户授权，在专用测试资料库中操作。不要把个人会话、状态库或日志放入仓库和分发包。

## 试用与复核

- [试用指南](TRIAL.txt) 含新来源的启停方式和 PowerShell 示例。解压后启动 `FocusGarden-Windows-1.5.0/FocusGarden.Windows.exe`。程序自带 .NET 10 桌面运行时，未签名。
- 原机验收包 `FocusGarden-Windows-1.5.0-win-x64.zip` 共 70,485,938 字节，SHA-256 为 `CB461069E0E8401B449AE49F93F99CD1D62AB5CEC7DEE099BC65D0E83E66F68D`。GitHub 下载包在独立的 Windows 环境中从同一份源码构建。ZIP 时间戳会影响校验值，下载后请使用发布页的 **SHA256SUMS.txt**。
- 270 个条目逐个比对未压缩内容，均与发布目录一致。去除顶层目录，按原大小写和斜杠路径、制表符、小写 SHA-256 生成清单。行按 Ordinal 排序，UTF-8 无 BOM，LF 分隔且无结尾换行。清单 SHA-256 为 `86644381592a734c8d335cfd7fe38d8e9bd6a48edadb9d755935a95c0a3fabbb`。
- 本机复核目录 `review/` 提供原 ZIP、同名校验文件及隔离样例图。截图 `quiet-12.png`、`one-turn.png`、`mixed-zh.png`、`sources-zh.png`、`alerts-en.png` 均来自发布程序集的离屏渲染。

## 提醒规则

从爪印打开「更多 → 任务提醒」。新安装及旧版升级均不自动启用任何来源。选中的来源保存在独立的 `Data/reminders.json`。重开后继续检查，关闭后取消轮询。在本机以明文保存来源、会话与轮次编号、时刻、状态、已读和用户自填的验收项。提醒故障不影响原有 `focus.json` 和 `desktop.json`。

- 默认重要模式下，成功只进入折叠记录。场景包括定时和自动化成功。最近 30 轮按来源、会话合并，可再展开查看各轮时刻和结果。
- 勾选「完成时提醒」或写下验收项后保存，只对选中的来源、会话和轮次生效。自动状态和本轮选择只使用一个去重键。终态不被晚到的进行中覆盖。
- 待确认优先，其次失败、中断，最后是请求的成功。每批只选最高优先级的一个气泡，其他未读留在浮卡里。已有更高或同优先级的气泡时不连续打扰。隐藏、穿透、浮卡已打开或其他气泡正在显示时只保留未读。专注到点提示优先。
- 「每轮完成都提醒」对之后的成功生效。切回重要模式后普通未读回到记录，已单独选择的轮次和问题仍保留。已读记录、重复事件、监听前的历史不重新弹出。失联、任务消失、一次未读到状态都不构成完成。
- 状态文件不可写时保留错误提示并允许重试。新启用的来源必须先保存成功才开始读取。文件损坏时停止检查并保留原件。

## 本机来源与边界

**Codex**　仅解析 Windows 已安装的官方应用包，不从当前目录查找可执行文件。选择后约每 12 秒检查本地会话文件名、大小和修改时间。按 UTC 检查今天、往前六天和次日的日期目录，每个目录最多枚举 2,048 个候选，取最近修改的 8 个会话。候选变化时才在后台启动独立的 Codex 标准输入输出进程。每次请求最新 30 轮，最多保留一轮尚未结束的最新状态。旧日期目录、其他安装渠道、云端和 WSL 会话不保证覆盖。

时景只发初始化和 [Codex App Server 的 thread/turns/list 请求](https://developers.openai.com/codex/app-server/)，指定 `itemsView=notLoaded`，响应须声明未加载且 `items` 为空。时景不打开会话正文，不请求标题、预览、消息、密钥或账户信息，不恢复会话、不调用模型、不安装钩子、不修改 Codex 配置。Codex 自身负责索引和本机状态处理。子进程不继承 API 令牌，使用临时凭据模式。接口缺陷或不兼容显示不可用，不回退读取聊天文件。明确失败可报告，完成和中断必须有可靠结束时间。独立进程看到未结束的中断标记只显示「状态待核实」。该接口没有可靠的待确认信号。

**本机脚本**　选择后仅枚举 `Data/TaskSignals` 的状态文件名。不执行脚本、不读文件内容、不删除文件。会话与轮次使用各自的 32 位 GUID，UTC 毫秒时间戳标识事件时间，状态为 `running`、`waiting`、`completed`、`failed` 或 `interrupted`。支持待确认，但不代为确认或执行。需要任务脚本主动写入信号，未接入的程序不会自动被识别。

## 实测

Windows 11 x64、单屏 1920 × 1080、96 DPI。.NET SDK 10.0.405、Desktop Runtime 10.0.16。测试器在从未切换到前台的独立 Win32 桌面中运行，使用合成数据与定向消息。真实应用启动测试使用从候选 ZIP 解压的独立副本，未接触个人会话。

| 项目 | 已验证 | 边界 |
| --- | --- | --- |
| 核心与构建 | Release 及桌面测试器零警告、零错误。xUnit 73/73，含新增 20 项提醒回归 | 未运行 Mac 工程 |
| W14 普通完成 | 连续 12 条普通成功，0 个任务气泡、0 条未读，浮卡未打开，托盘文字和桌宠画面不变。折叠成同一会话。超过 30 轮后重读不会复活过期记录 | 测试数据合成 |
| W14 重要与恢复 | 单轮勾选、仅验收项、两者同时选择均只提醒一次。混合事件优先待确认，切换模式、全部已读、重复投递、重开、关闭来源及提醒文件损坏均已覆盖 | 未使用真实个人任务 |
| W14 本机接入 | 已安装 Codex CLI 0.180.0-alpha.5.1 配独立合成资料库，成功读取未结轮次与明确完成。脚本状态文件触发待确认、失败与中断。独立程序重开无重放 | Codex 失败和中断分支使用协议夹具，未人为中断真实任务 |
| W01–W04 | 单实例、合成编辑器焦点、普通模式与穿透模式点击、拖动重开、隐藏与找回、左右键托盘回调、Esc 返回 | 真实 Explorer、Win+B、实体键鼠、输入法、虚拟桌面、多屏和物理 DPI 切换待测 |
| W05–W08 | 实跑计时 60 秒只写一条，截止时间精确。保留专注到点气泡。重开、暂停、早停、坏档保留、写入重试与模拟跨日休眠通过 | 真实睡眠、锁屏和系统重启待测 |
| W09 | 中英文、控件名称、减少动态效果和 UI Automation 切换来源。资源见下表 | 读屏与复杂长时负载待测 |
| W10 | 中文含空格的新目录自包含启动。包内只含程序、依赖、运行时 JSON 和 README。核查无用户数据、测试日志、项目调试符号、本机路径及常见凭据标记。0.1.1 和 1.4.0 样例均可恢复暂停、语言、手记及原轮次，不自动启用提醒 | 未签名，未在其他机器安装验证 |

首次端到端测试暴露了辅助技术切换复选框未启动来源的问题，已改用状态变化事件。解压复测还发现测试器与程序原子替换文件时存在读取竞争。测试器已允许文件共享替换，只对临时共享冲突短暂重试。最终在同一份 ZIP 上核验。

## 复跑命令

如需逐文件复核发布包，请使用 .NET SDK 10.0.405 和保留仓库原始 LF 换行的源码副本。可用 `git -c core.autocrlf=false clone --branch v3.10.1 https://github.com/Sealdot/focus-garden.git` 新建副本。本次对照构建中，自动转为 CRLF 后，`README.txt`、`FocusGarden.Windows.dll` 和 `FocusGarden.Windows.exe` 的校验值发生了变化。

在 `Windows/` 内使用新输出目录。不要与用户正在使用的试用进程并行执行。仅 `codex` 与 `alert-package` 两项需要本机安装兼容的 Codex。两者均自行生成空白资料库和样例，不需要个人登录或选择真实会话。

```powershell
$ErrorActionPreference = "Stop"
$run = Join-Path (Get-Location) ("artifacts\check-" + [Guid]::NewGuid().ToString("N"))
$pkg = "FocusGarden-Windows-1.5.0"
# 内含 dotnet build、dotnet test tests/FocusGarden.Tests -c Release 和 win-x64 自包含发布
.\Build-Trial.ps1 -Output $run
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
foreach ($test in "reminders","codex","ui","recovery","resources") {
    dotnet $driver $test "$run\$test"
    if ($LASTEXITCODE) { throw "$test failed" }
}
foreach ($test in "alert-package","typing","package") {
    $target = "$run\中文 试用 $test"
    Expand-Archive -LiteralPath $zip -DestinationPath $target
    dotnet $driver $test "$run\$test" "$target\$pkg\FocusGarden.Windows.exe"
    if ($LASTEXITCODE) { throw "$test failed" }
}
```

升级验证可将 `$oldExe` 和 `$newExe` 分别指向旧版和本版的全新解压副本，然后执行 `dotnet $driver upgrade "$run\upgrade" $oldExe $newExe`。测试器拒绝已有 Data 的目录。不同版本使用不同的测试目录。

## W09 资源样本

三个独立进程并行采样约 5 分钟。浮卡关闭、来源默认关闭、无真实 Shell 图标，使用软件渲染。CPU 为单逻辑核平均占比。工作集与句柄依次为起点、峰值和终点。

| 状态 | CPU 增量 | 单核均值 | 工作集 MiB | 句柄 |
| --- | --- | --- | --- | --- |
| 可见空闲 | 422 ms | 0.14% | 67.16 / 84.11 / 84.11 | 388 / 396 / 387 |
| 可见专注 | 531 ms | 0.18% | 70.20 / 88.09 / 88.09 | 394 / 410 / 401 |
| 隐藏空闲 | 140 ms | 0.05% | 69.48 / 72.85 / 72.85 | 396 / 404 / 398 |

句柄从峰值回落。工作集在末次采样仍接近峰值，五分钟数据不能判断长期趋势。尚未采集真实 Codex 高负载期间的 CPU 和内存占用。
