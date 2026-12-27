# Windows 接续记录

**Windows 1.6.0 x64 · 2026-12-27**　[下载与版本说明](https://github.com/Sealdot/focus-garden/releases/tag/windows-v1.6.0) · [下载包 SHA-256](https://github.com/Sealdot/focus-garden/releases/download/windows-v1.6.0/SHA256SUMS.txt)

**下一步**　在专用环境验证实体输入、读屏、Explorer 真实托盘、系统缩放、多屏和睡眠。如需验证真实额度，另行取得测试账号授权。不要使用个人资料作为样本。

## 试用与复核

[试用指南](TRIAL.txt) 说明启停、升级和本机脚本接入。完整解压到可写目录，启动 `FocusGarden-Windows-1.6.0/FocusGarden.Windows.exe`。不需要安装 .NET，程序未签名。

[Windows 实现](https://github.com/Sealdot/focus-garden/commit/18028ce04ffbcb517851813bcc73b4bd951e08ca) 从 1.5.0 的 `7d5cfb7` 接续。[独立的 Windows 构建](https://github.com/Sealdot/focus-garden/actions/runs/52086215003) 使用相同源码，通过 96 项单元测试、隔离桌面提醒与计时测试，并从 1.5.0 公开包验证升级。压缩时间等信息会影响 ZIP 的校验值。解压后 270 个文件的路径和内容均一致。

| 对象 | SHA-256 |
| --- | --- |
| GitHub 下载包 FocusGarden-Windows-1.6.0-win-x64.zip | `6ddbd9c77653f56fa648e6124db9f2885d01b7943edfd4b133ef4f5881646630` |
| 原机验收 ZIP（70,501,056 字节） | `df70225e05977bc6a9839219adeda970959ebd735432eb90abb7817e6d074ad0` |
| 270 个文件的总清单 | `ff098606e69e1b4a9e8bd83739c86b0cfee0477556c3cd0415c65d83be4659e3` |
| FocusGarden.Windows.exe | `04dfbf10a287eb1745931994e970fc4017071d1e28137d4fa19bd6e197d48921` |
| FocusGarden.Core.dll | `41b8ef9ef690a2c18d896427b6a76deff5f257acf4c24e5e5be26ba5826c83a6` |
| FocusGarden.Windows.dll | `34ad87c7f51ce962cd7a111ba247f4ad4589b3bde16efcd3ee25adc9bad1b84e` |
| README.txt | `6c8adfd62704746071a4362ddea422b1b0f26960aa70e4360dc3e7aa57ee0daa` |

忽略 ZIP 中的目录。对每个文件取去除顶层文件夹后的原大小写相对路径，分隔符为 `/`，再接一个 TAB 和未压缩内容的 SHA-256 小写十六进制。整行按 StringComparer.Ordinal 排序，用 LF 拼接，无结尾换行，对 UTF-8 无 BOM 字节取 SHA-256。解压内容逐项匹配发布目录。

## 提醒和已读

- 首页专注区下最多展示一条额度提示和一条任务。额度与任务共享未读数、气泡和详情入口。待确认最优先，其次是失败与中断。专注到点仍优先显示。关闭气泡不打开浮卡。
- 普通提醒点 × 或打开详情就读掉这一条，详情保留到离开。任务用来源、会话、轮次、状态和事件时间匹配。额度在首次提醒时分配事件编号，低值变动只更新数字。旧详情不能影响同一任务的新事件或新额度周期。
- 首页在布局渲染后记录完整出现在可见区域内的条目。点「收起」、按 Esc 收卡或主动切回托盘时只读掉展示过且仍匹配的普通完成和额度轻提示。单独要求的完成、失败、中断、额度用尽不自动清。切页、失去焦点、隐藏、气泡超时或被替换不表示已读。
- 待确认和有验收项的任务不被 ×、打开详情或批量已读处理。逐条「仅标为已读」或「已核对」不会批准或拒绝任何请求。仍待确认的轮次留在进行中。
- 默认重要模式保留最近 30 轮，按来源和会话折叠。普通成功、定时和自动化不改变未读、气泡、栗子或托盘。选择「完成时提醒」或留下验收项仅对本轮生效。切回重要模式不重放。
- 三个来源各自默认关闭，选中并保存成功后才开始查询。沿用 `Data/reminders.json`，异常时保留原件，写失败可重试。明文存储轮次编号、状态、用户检查项、已读标记及可选的额度快照，自动备份可能保留上一版。专注数据和桌面偏好独立。

## 支持范围

**Codex 额度**　只解析本机 Windows 商店版 Codex。用户单独启用后立即查一次，以后约每 5 分钟查询。独立后台进程通过标准输入输出握手，唯一业务请求为 [account/rateLimits/read](https://developers.openai.com/codex/app-server/)，跳过重置积分详情。由 Codex 使用它自己的登录和网络。时景不请求账户身份、凭据、消息或标题，不调用模型，不发起登录。只解析主、次额度窗口的已用整数百分比、周期分钟和预计重置 Unix 秒。禁用即取消轮询，丢弃迟到响应并清除当前额度状态，不改变任务来源。

首次不超过 15% 时轻提醒。2% → 1% 不重复，0% 可单独提醒。旧预计时刻已到且新时刻在未来，实测余额回升才确认新周期。计时、失联或漂移本身不代表重置。两个周期独立，暂缺时保留上次记录并标明。接口缺失、数据无效、无可用登录或网络失败时显示不可用。**与 Mac 的差异**是只提供 Codex 额度，不读取账户标识，因此不能探测账号切换，换账号前请关闭，换好再开启。没有 Devin 入口。

**Codex 轮次**　约每 12 秒检查最近一周的会话文件名、大小和修改时间，最多 8 个会话，每个目录最多枚举 2,048 个候选。文件变化才查询 `thread/turns/list`，最多 30 轮，要求 `itemsView=notLoaded` 且消息项为空。此路径继续使用临时凭据模式和离线代理设置。不确定的中断显示状态待核实。该接口不提供可靠的待确认信号。WSL、云端和其他安装渠道不保证覆盖。

**本机脚本**　仅枚举 `Data/TaskSignals` 下的状态文件名。支持进行中、待确认、完成、失败、中断。不读文件内容，不运行脚本，不安装钩子，不改原工具配置。脚本主动报信的格式见试用指南。

## 本机实测

Windows 11 x64，单屏 1920 × 1080，96 DPI。.NET SDK 10.0.405，.NET 与 Windows Desktop Runtime 10.0.16。测试器使用未切到前台的独立 Win32 桌面、定向消息、UI Automation 和隔离合成数据。额度测试只使用合成响应和读取替身，未访问真实账户或个人任务。

| 项目 | 证据和结果 |
| --- | --- |
| Release 与核心库 | 主程序及桌面测试器零警告、零错误。xUnit 96/96，含 23 个新增用例，覆盖窗口换序、暂缺、重复、错误响应、跨周期、旧事件、写盘与重启 |
| W14 已读同步 | 发布程序集 `sync` 36 项检查。×、点气泡和详情、主动收起、渲染前收起、超时、被替换、隐藏、其他未展示消息、失败、待确认、验收项和中英文显示均通过 |
| W14 额度 | 只发一条额度业务请求的合成协议测试通过。2% → 1% 保持同一气泡，关闭后重启不重放，0% 再提醒。确认重置后只显示一行。未授权、首次写入失败、不可用、取消中的迟到回复均覆盖 |
| W14 任务来源 | `reminders` 33 项、`codex` 7 项。商店版 Codex 配独立合成资料库验证未结束和明确完成。脚本验证确认、失败与中断。文件损坏保持原件 |
| W14 原包 | 解压运行 `alert-package` 41 项。12 次成功为零气泡、零未读。待确认和验收项逐条处理后重开不重放。切换每轮提醒后点 × 写回已读，超时保留两条，主动收卡只清一条，打开另一条详情立即清零 |
| W01–W04 | `typing` 10 项，跨进程点击和拖动期间合成输入留在原光标。真实解压程序验证点击、点穿、拖动、隐藏、恢复和模拟托盘回调。离屏 `ui` 41 项，含 Esc、语言、错误输入、重试、快捷操作及像素对照 |
| W05–W08 | `recovery` 4 项。坏档、重试与恢复通过。单测覆盖假时钟回拨、跨日和重新启动。实跑记录见下文 |
| W09 资源 | 使用软件渲染，三个隔离进程各采样 300.1 秒，所有任务来源关闭。按单逻辑核计，空闲 0.167%、专注 0.266%、隐藏 0.047%。峰值工作集分别为 84.22、88.04、74.33 MiB。三组末次句柄数均低于起点 |
| W10 兼容 | 0.1.1、1.4.0、1.5.0 各用旧 ZIP 创建合成暂停轮次，再复制到新包。保留原轮次、手记、语言、时长，均只结算一次。1.5 的每轮选择保留，额度默认关闭 |
| W10 包检查 | 候选 ZIP 无 Data、测试记录、调试文件、个人路径及常见凭据标记。验证了应用程序集不嵌入调试符号。说明文件与 TRIAL.txt 逐字节相同 |

原包解压到含中文和空格的独立目录，验证点击路由、单实例、点穿、恢复、真实 60 秒专注。计时写回一条，截止时间精确，UI Automation 调用至发现保存为 62.17 秒。无浮卡抢占，重开没有重复记录。 `package` 共 65 项检查通过，包括退出后计时、暂停重开、取消早停、确认早停不多记以及暂停后退出。

本机 `review` 目录保留原 ZIP、同名校验文件和隔离截图。重点检查 `low-zh.png`、`reset-zh.png`、`quota-detail-zh.png`、`routine-zh.png` 及 `mixed-en.png`。未读为零时的首页和计时页中文截图与 1.5 对应截图 SHA-256 相同。

**未实测**　真实账户额度及限额服务、个人会话、真实 Codex 故障和中断、实体键鼠、输入法、读屏、Explorer 与 Win+B、虚拟桌面、多屏与物理 DPI 切换、实际睡眠锁屏及系统重启、开启来源后的长期负载、其他用户的桌面环境和签名发行。额度请求是否成功还取决于安装渠道、上游版本、登录和网络。未运行 Mac 工程。

## 复跑命令

复核发布包时，使用 .NET SDK 10.0.405 并保留 LF 换行。可以用 `git -c core.autocrlf=false clone --branch windows-v1.6.0 https://github.com/Sealdot/focus-garden.git` 新建副本。检查 `dotnet --version`，确认实际使用的 SDK。

进入 `Windows/`。每轮使用新的隔离目录，避开用户正在使用的客户端。以下命令使用已安装的兼容 Codex 和临时合成轮次。额度仅在 `sync` 中用内存响应测试。不要为自动化测试启用个人账号。

```powershell
$ErrorActionPreference = "Stop"
$run = Join-Path (Get-Location) ("artifacts\verify-" + [Guid]::NewGuid().ToString("N"))
$pkg = "FocusGarden-Windows-1.6.0"
# 含 dotnet build、dotnet test tests/FocusGarden.Tests -c Release 和 win-x64 自包含发布
.\Build-Trial.ps1 -Output $run
$zip = "$run\$pkg-win-x64.zip"
if ((Get-FileHash -LiteralPath $zip).Hash -ne ((Get-Content "$zip.sha256") -split ' ')[0]) {
    throw "ZIP checksum mismatch"
}
dotnet build tests/FocusGarden.DesktopTests -c Release -m:1 -o "$run\driver"
if ($LASTEXITCODE) { throw "Driver build failed" }
$driver = "$run\driver\FocusGarden.DesktopTests.dll"
foreach ($lib in "FocusGarden.Core.dll","FocusGarden.Windows.dll") {
    Copy-Item -LiteralPath "$run\$pkg\$lib" -Destination "$run\driver"
}
foreach ($test in "sync","reminders","ui","recovery","codex","resources") {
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

升级验证分别将 `$oldExe` 和 `$newExe` 指向旧版和本版的全新解压副本，执行 `dotnet $driver upgrade "$run\upgrade" $oldExe $newExe`。每组使用不同测试目录。测试器拒绝已有 Data 的目录。
