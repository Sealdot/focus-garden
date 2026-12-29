# Windows 接续记录

## Windows 1.14.0 x64 · 2026-12-29

[下载与版本说明](https://github.com/Sealdot/focus-garden/releases/tag/windows-v1.14.0) · [SHA-256](https://github.com/Sealdot/focus-garden/releases/download/windows-v1.14.0/SHA256SUMS.txt) · [操作指南](README.md) · [与 Mac 的差异](ALIGNMENT.md)

本版合并了 1.13.0 的正计时、休息、按日回看与结果记录，以及 1.14.0 的爪印日历、默认时长与补写标题。上一公开版是 [1.12.0](https://github.com/Sealdot/focus-garden/releases/tag/windows-v1.12.0)。1.13.0 仅在本机试用。两版均用合成数据分别验证了直升。

| 文件 | SHA-256 |
| --- | --- |
| [GitHub Windows 1.14.0 ZIP](https://github.com/Sealdot/focus-garden/releases/download/windows-v1.14.0/FocusGarden-Windows-1.14.0-win-x64.zip)（70,643,592 字节） | `741382c198ba616fbaf9ab7fdf81b6cc1450b46599262a1d2fa352347759eaf0` |
| 解压后 272 个文件的相对路径与内容清单 | `7c9fe3ff5ff51a5130d56f10c5a0170054efbae659318e6727e41c5d09f8b3f0` |

[GitHub Windows 构建](https://github.com/Sealdot/focus-garden/actions/runs/52483194945)使用 [Windows 源码 7c226164](https://github.com/Sealdot/focus-garden/commit/7c2261649e3f70a3d4990015104b0fcc77e504e1) 和 .NET SDK 10.0.405。257 项单元测试通过。另有 25 组 668 条检查通过，包含 25 条桌面隔离检查。隔离桌面复测了爪印日历、工作室、提醒、暂停恢复和普通用户的任务协调。另用六份全新解压的程序逐项试用，并从公开版 1.12.0 升级。公开 ZIP 与原机 ZIP 的封装不同，解压后 272 个文件的相对路径和 SHA-256 全部一致。校验下载请使用上表第一行。

### 1.14.0 原机开发与验证

**下一项可以做**　在工作室里按已关联的待办或项目筛选历史。区分当时归属和现在的关联，不从同名或路径推断。另可做离开时段的预览和手动扣减，优先检查已暂停片段和跨日分摊。桌宠成长装饰、到点相片和独立冲泡时钟未做。

### 本次变化

- 工作室加爪印日历。翻月、回今天、前后跳有记录日期。周图从周一到周日，柱高以该周最大值为参照。选日显示原始轮次，沿用结果、手记和待办入口。主页、空闲杯子、按日列表与日历共用按历史和时区缓存的本机索引，不另存统计表。
- 已保存轮次按编号去重。只走有效区间，跨暂停和午夜携带不足一秒的余量，在每个日期边界取累计整秒的差。零秒保存只在开工日留标记。未结算、写入失败和休息不增加时长。5 分钟浅印，每满 25 分钟一枚，100 分钟以上继续计数，周、月累加各日整印。
- 快捷按钮和「只用于本轮」只改变下一次倒计时。选择明确关联项目的未完成待办后，项目默认优先于个人，单次时长优先于两者。个人值保存在 `desktop.json`，项目值在 `topics.json`，可恢复继承。旧值缺省 25 分钟和跟随个人。保存失败沿用旧值，运行中不改时长，不影响休息或邀请开关。
- 专注和正计时可以补写空标题。输入框不会预填关联待办，仅在用户点保存且原编号仍有效时写一次。到期和退出清除未保存文字，失败时本轮内可重试。保留标题入历史的原选择、已保存轮次和待办。

### 实测与原件

Windows 11 x64 26300，PowerShell 7.6.9，.NET SDK 10.0.405，运行时及 Windows Desktop 10.0.16。重活持有 `Local\SealdotWindowsBuild_1229`，先查两盘、内存、CPU 和其他构建，低优先级串行，编译并行度 1，停用共享编译器。主程序与测试驱动 0 警告、0 错误。单测 257/257，无跳过。748 行 PASS 包含 29 行私有桌面检查，其余 719 行为功能与环境检查，开发预跑、截图和独立复算不重复计数。

| 场景 | 组数 | 原始 PASS 行 |
| --- | ---: | ---: |
| 同包 DLL、模块及协议 | 21 | 529 |
| 解压运行的独立程序 | 6 | 155 |
| 1.12.0 与 1.13.0 分别直升 | 2 | 64 |
| 合计 | 29 | 748 |

- `paws` 34 行。合成周 8 条记录，按日秒数为 1621、299、300、3000、4500、6000、7500。合计 23,220 秒，15 枚整印。通过旧编号保存结果不会重复计时。另测同名待办、默认继承、只改本轮、设置和标题写入受阻、重试与超时。单测另验跨年、夏令时、跨午夜小数和跨年暂停。
- 新解压副本分别运行 `paws-package`、`studio-package`、`todo-package`、`topics-package`、`typing`、`package`。两版直升先由原程序保存一轮再暂停另一轮，退出后用合成数据副本核对原记录、暂停时点、语言、项目、个人偏好与结果。从 1.12 直升的两轮合计 8 秒，从 1.13 直升的两轮合计 6 秒。两版的桌面、项目和待办数据与旧样本逐字节一致。新包两次启动核对个人 31、项目 46、本轮 10 分钟和补写标题，见 `work114\paw-package-audit.json`。实跑一分钟计时保存一次 60 秒，暂停再开保留截止点，编辑器焦点与插入位置保持。日志里的 1.8 和 1.11 指功能引入版本。
- 仅用从未切换的私有桌面、合成数据、空白配置与离线响应。Codex 只在隔离空目录验证协议，未调用真实模型或额度。未读写系统剪贴板、开浏览器、接入个人任务或账号。真实前台、输入法、多屏、缩放、读屏、睡眠与锁屏恢复及用户实际时区切换未验。文章、提醒、放行和照看按同包 DLL 回归，本轮未重跑这几项的独立程序全套。

根目录 `GARDEN-WIN-SYNC-1229`。交付见 `review114\REVIEW.md`。ZIP `review114\FocusGarden-Windows-1.14.0-win-x64.zip` 共 70,643,592 字节，SHA-256 `492a5268ae600b87a26b7d8d19c7a2d658cd0fb0d2e6d506cc75bbfedafb94e1`。相对路径与小写 SHA-256 以制表符相连，逐行 Ordinal 排序、UTF-8 无 BOM、LF 分隔无末尾换行。272 文件清单 SHA-256 `7c9fe3ff5ff51a5130d56f10c5a0170054efbae659318e6727e41c5d09f8b3f0`。

- `work114\final\tests\core.trx`、`final-build.log`、`driver-build.log`、`final-audit.log`、`final-files.tsv`、`checks.csv` 和 `checks\` 保存测试原件。每个模式有独立日志，各组路径和原件哈希见 CSV。截图精选在 `review114\screenshots\`。55 张精选与 89 张原始截图的对应见 `work114\screenshots.csv`。
- `work114\paw-audit.json`、`upgrade-audit.json`、`old-hashes.csv` 和 `copies.csv` 分别记录合成数据复算、旧版升级、旧原件与各解压副本核对。累计源码包及摘要在 `review114`，还原日志为 `work114\bundle-<短提交>.log`。
- 可按 `./Build-Trial.ps1 -Output <新目录>` 构建，用 `dotnet build tests/FocusGarden.DesktopTests -c Release -m:1 -p:UseSharedCompilation=false` 构建驱动，复制包内两个 FocusGarden DLL 到驱动目录。执行 `dotnet <驱动 DLL> paws <新日志目录>` 或 `dotnet <驱动 DLL> paws-package <新日志目录> <新解压的 exe>`。直升用 `upgrade <新日志目录> <旧包 exe> <候选 exe>`，每次都用独立的干净副本。

## Windows 1.13.0 x64 本地试用 · 2026-12-29

独立分支 `windows/focus-studio`，以 1.12.0 `windows/read-originals` 的 `c7dd7d8bed48f59850549e3cb3b838f7a34b3e11` 为直接基线。保留旧分支与 `review112` 原件。仅改 Windows 目录。1.13.0 未单独发布，相关改动随 1.14.0 一起发布。本次按协调方的 3.16.0 清单和 [Mac 指南](https://github.com/Sealdot/focus-garden/blob/main/docs/focus-companion.md)对照，未取得 3.16.0 标签，不据此推定完整对齐。见[试用说明](TRIAL.txt)、[验收用例](ACCEPTANCE.md)和[差距表](ALIGNMENT.md)。

### 记录与专注

- 首页三种计时模式。选模式不启动。正计时从零开始，按有效时间累计，点「保存记录」直接结算，满 24 小时自动结算。提前结束倒计时与休息需确认。休息默认 5 分钟，单独改时长，保留原任务输入，不进入专注历史。休息结束后需主动开始下一轮。
- 首页时长进入按日视图。「更多 → 记录与工作室」查看最近五轮，可继续加载或跳到开始日期。按本地日期切分暂停区间和有效秒数，汇总包含筛选内所有轮次，跨午夜的分片仍共用原编号。计时写入失败时保留原截止点，工作室更改不会覆盖待重试的计时。
- 完成了、有进展、被打断均需主动选择并保存，未选择为未反馈。可单独补充文字，保留手记。结果未保存时可收起后返回，限一份本次运行草稿。待办另行完成或重开。新关联只写编号，原来可选的标题写入不变。旧轮次也可以留到下次，不按同名合并。
- 待确认和带验收项的提醒均可稍后处理，保留未读和徽标。清理最近列表须单独确认，保留未读和验收项，已移除轮次保留防重复所需的时间、状态和编号。关闭电脑照看先展示影响，确认后才停止并清除照看记录和对应聊天。单独清空照看记录不停止采样或排队。

### 本机验收

Windows 11 26300 x64，PowerShell 7.6.9，.NET SDK 10.0.405，自包含 .NET 与 Windows Desktop 10.0.16。重活进程持有 `Local\SealdotWindowsBuild_1229`，检查空闲内存、磁盘和在途任务后低优先级串行执行，编译并行度 1，停用共享编译器。主程序和测试器最终构建 0 警告、0 错误。单元测试 240/240，无跳过。与离屏检查分别计数。

| 场景 | 组数 | 原始 PASS 行（每组含 1 行隔离检查） |
| --- | ---: | ---: |
| 同包 DLL、协议与模块 | 20 | 495 |
| 全新解压的独立程序 | 9 | 227 |
| 从 1.12.0 直升 | 1 | 28 |
| 总计 | 30 | 750 |

- 同包工作室 40 行，覆盖日期切换、旧记录、时长、草稿、关联、长清单、磁盘失败和重试。原包工作室 23 行，分别启动、恢复暂停、保存及再开验证。1.12.0 原包先生成合成数据，新包读入同一轮次，核对编号、语言、开关、暂停计时、工作室结果及同名待办。没有修改冻结包或读取实际用户资料。
- 其余包含来源与提醒、协调回执、照看与清理、文章、聊天、等待、会议免扰、待办、输入焦点、损坏恢复等。仅在未切换的 Win32 私有桌面和隔离目录验收。系统打开和复制使用记录请求的替身。Codex 仅用空白隔离资料、合成轮次和协议替身，不发起真实模型请求或额度查询。原包照看检查仅看本机整机汇总读数。
- 开发期首轮跨午夜断言把 1.2 秒与 1.9 秒的合计算错，已分验两天的 1 秒和 2 秒及总计 3 秒。中间构建发现的命名空间引用已修正。项目提醒原包首轮的检查名写死了 1.12，已改为读取程序版本。保留原始日志，使用同一 ZIP 在 label-check 目录重新解压并复跑，仅计新版日志。直升日志中的 1.8 和 1.11 指功能引入版本，原包版本以审计为准。 开发期试跑不计入最终结果。

### 可复核原件

任务目录 `GARDEN-WIN-SYNC-1229`。原始结果在 `work113`，试用件在 `review113`。

- `review113\FocusGarden-Windows-1.13.0-win-x64.zip`，70,633,929 字节，SHA-256 `48cb9c451b1af9e4263a49a1d55bd59337828ace0548079a7fe604714a03df46`。解压文件夹含 `FocusGarden.Windows.exe`，普通用户运行。已验证 272 个文件，清单摘要 `850cd3f406302fe9cd2917796ef51c22f75e733c2d333dca01e37cbb137bae8b`。
- `work113\final\tests\core.trx` 为原始单测。`checks.csv` 逐组列出日志路径、行数和 SHA-256。`checks\from-1.12.0\upgrade\upgrade.log` 为直升日志。`driver-build.log`、`final-build.log`、`final-audit.log`、`final-files.tsv`、`old-hashes.csv` 为构建、包审计、文件清单和基线校验。`copies.csv` 核对所有新版副本的 272 个交付文件，`studio-audit.json` 另查隔离数据中的关联编号和标题。
- `review113\REVIEW.md` 列出提交、增量 bundle 与哈希、截图、原件链接和边界。还原时须具备 c7dd7d8b 基线，在空白本地裸仓导入该基线，再验证并导入增量，执行 `git fsck --full` 和 Windows 目录树比对。不要在已有用户目录执行升级测试。

### 复跑要点

以下从 Windows 目录执行。准备可写的新路径，使用已配置的本机 .NET 10 SDK，确保同用户没有打开其他试用程序。先检查资源并持有上面的进程互斥，勿切换用户桌面。`$out` 是空的验收目录，`$old` 是单独解压的 1.12.0 原程序路径。每个程序模式都用另一份全新解压副本，不使用真实数据或已绑定账户。

```powershell
dotnet build tests/FocusGarden.DesktopTests -c Release -m:1 -p:UseSharedCompilation=false -o "$out\runner"
.\Build-Trial.ps1 -Output "$out\trial"
$trial = 'FocusGarden-Windows-1.13.0'
$driver = "$out\runner\FocusGarden.DesktopTests.dll"
foreach ($dll in 'FocusGarden.Windows.dll','FocusGarden.Core.dll') {
    Copy-Item -LiteralPath "$out\trial\$trial\$dll" -Destination "$out\runner"
}
foreach ($mode in 'studio','ui','todos','care','gate','reminders') {
    dotnet $driver $mode "$out\checks\$mode"
    if ($LASTEXITCODE) { throw $mode }
}
foreach ($mode in 'studio-package','upgrade') {
    [IO.Compression.ZipFile]::ExtractToDirectory("$out\trial\$trial-win-x64.zip","$out\$mode")
    $exe = "$out\$mode\$trial\FocusGarden.Windows.exe"
    if ($mode -eq 'upgrade') { dotnet $driver upgrade "$out\checks\upgrade" $old $exe }
    else { dotnet $driver $mode "$out\checks\$mode" $exe }
    if ($LASTEXITCODE) { throw $mode }
}
```

未验真实用户账号、额度、在线问答、线上原文、系统浏览器和系统剪贴板，未操作真实任务或验证实际第三方接入。未验真实桌面和多屏、休眠、锁屏、生产会议免扰、跨账户及管理员运行。未做安装器、签名或发布。

## Windows 1.12.0 x64 · 2026-12-29

[下载与版本说明](https://github.com/Sealdot/focus-garden/releases/tag/windows-v1.12.0) · [SHA-256](https://github.com/Sealdot/focus-garden/releases/download/windows-v1.12.0/SHA256SUMS.txt) · [Windows 源码](https://github.com/Sealdot/focus-garden/commit/c7dd7d8bed48f59850549e3cb3b838f7a34b3e11) · [GitHub Windows 构建](https://github.com/Sealdot/focus-garden/actions/runs/52470652755)

本版包含 1.11.0 的项目、兴趣、会议免扰和电脑摘要，以及 1.12.0 的原文阅读、近期推荐、问题预览和待处理保护。1.11.0 只在本机验收。上一公开版为 [1.10.0](https://github.com/Sealdot/focus-garden/releases/tag/windows-v1.10.0)。使用隔离数据分别验证从两版升级。

| 下载校验 | SHA-256 |
| --- | --- |
| [GitHub Windows 1.12.0 ZIP](https://github.com/Sealdot/focus-garden/releases/download/windows-v1.12.0/FocusGarden-Windows-1.12.0-win-x64.zip) | `38b8095c3e5a1804b0f46eeb3c04feef48f6d7d617e1301e94e9b35c94705efb` |
| 272 个文件的总清单 | `2079c41126635da1205d9482b4bc4271c2bbb8f18c44331ac6d5434a00631a5c` |

公开 ZIP 从冻结提交 `c7dd7d8b` 在 GitHub Windows 运行器上构建。与下方原机 ZIP 的压缩元数据不同，解压后 272 个文件的路径和内容逐一相同。清单去掉顶层目录，路径使用正斜线。每行用制表符连接相对路径和文件 SHA-256 小写十六进制，按整行序数升序排序，以 LF 分隔，末尾无换行，取 UTF-8 无 BOM 的 SHA-256。

### 发行包补充验证

[独立 Windows 环境](https://github.com/Sealdot/focus-garden/actions/runs/52471562415)核对同一 ZIP 及程序库摘要。使用解压所得的生产程序集调用系统剪贴板，问题预览与原文地址均成功回读，过期文章未覆盖剪贴板。正式列表读取逻辑在线取得一条符合条件的推荐，可进入近期列表。另用固定公开论文链接验证默认 HTTPS 交接，返回成功，浏览器进程从 0 增至 14。未检查页面最终内容或重定向，不能据此推断所有来源或所有默认浏览器都可用。未登录个人账号，未调用模型。

### 1.12.0 原机开发与验证

**原机后续验证**　原机离屏测试使用替身记录打开和复制请求。[平台对照表](ALIGNMENT.md)保留此时的验证范围，GitHub 上的补充验证见上节。仍需在独立测试机检查页面加载、没有 HTTPS 处理程序、复制权限受限、多屏以及休眠恢复。真实订阅问答未验。

### 原文、近期推荐与提问

- 从「更多 → 陪我等 AI → 看看 AI 前沿」进入。单次查看与关注独立。只有点桌宠邀请的标题、读原文按钮或文章卡的读原文，才交给 Windows 默认 HTTPS 处理程序。失败可重试、主动复制或展开地址。应用不查询浏览器历史或判断阅读进度。
- 按原始字符串再按解析结果校验。只接受 `huggingface.co/papers/YYMM.编号`、`huggingface.co/blog/文章`、`huggingface.co/blog/作者/文章` 和 `developer.nvidia.cn/blog/文章` 的 HTTPS 形式。标题与节选仅作文字资料。明确拒绝其他主机、用户信息、显式端口、查询、片段、反斜杠、点路径、百分号转义、命令符和附加参数。路径按白名单限制，一些有效但超出格式的原文也会被过滤。生产程序仅交出一个校验后的地址，不带命令行参数。
- 首页回到同一篇小卡，错过的邀请可从近期推荐找回。最近 8 篇按地址去重，仅本次运行，UTC 发布时间不超过 14 天。清空不重置冷却、批次或去重摘要。取消关注清空推荐并停止邀请，独立草稿保留。原有公开列表缓存最多 4 小时，关注的链接摘要仍由 `frontier.json` 单独管理。
- 「问 AI」进入编辑，可自己写或点选示例。预览标出原始标题、来源、日期、有无节选。正文可改、复制、返回保留或放弃修改。换篇阅读不覆盖输入，另起对话前确认。只有亲自确认发送才进入原有 Codex 订阅、额度与隔离检查。阅读和邀请不会调用模型。
- 暂停气泡保留已开启的监测与排队。停用前说明影响，停用任务来源后保留待确认和验收项，状态标为上次记录。首页区分等待放行与已批准但等待电脑恢复。陪等未关联时说明未设提醒。清单预览列出可选与跳过条数，空行不计。

### 构建与原件

Windows 11 x64 26300，PowerShell 7.6.9，.NET SDK 10.0.405，win-x64 自包含 .NET 与 Windows Desktop 10.0.16。共享 `Local\SealdotWindowsBuild_1229` 互斥，核对内存、磁盘与在途进程后低优先级串行执行。主程序和测试器构建均 0 警告、0 错误，单测 226/226 通过，无跳过。仅使用私有桌面、空白资料、合成轮次与离线源。用同包两个 DLL 做程序内测试，和独立解压副本的界面测试分开。未签名。

目录 `GARDEN-WIN-SYNC-1229/work112` 保存 `driver-build.log`、`final-build.log`、`final/tests/core.trx`、`final-audit.log` 和 `final-files.tsv`。归档与解压副本逐项核对 272 个文件，不含 Data、日志、测试器和调试符号。清单格式沿用 1.11。交付目录 `review112` 保留独立 ZIP、干净解压副本、截图、累计 bundle、校验文件和复核入口。

| 对象 | SHA-256 |
| --- | --- |
| FocusGarden-Windows-1.12.0-win-x64.zip（70,619,422 字节） | `e1ac94c0209dbe7abfb4a4ed49faf782dd14e7a617e95263d23a4bf59926315f` |
| final-files.tsv | `2079c41126635da1205d9482b4bc4271c2bbb8f18c44331ac6d5434a00631a5c` |
| FocusGarden.Windows.exe | `34216e61db0d1946bd977e12fc0e9d5609574c8e510649a9441abe676da81ef0` |
| FocusGarden.Core.dll | `e6554739924de8de01767a31f75d0782cc2e579e3b442f124babfe2186671f21` |
| FocusGarden.Windows.dll | `f43db337934890f5f3f7f9f182e4e47ab517354387e9990ac2dcf274b4abf099` |

开发期 `probe3/wait/wait.log` 保留一次失败。测试器切换英文后仍匹配中文静音说明。修正语言匹配后复跑通过。退出清空检查移到消息循环结束后，避免在关闭期间丢失断言。早期探测均不计入最终统计。

**29 组桌面与本地协议检查，694 条 PASS**。每组首条为私有桌面验证，合计 29 条，其他 665 条。每条是断言或等待条件的成功记录，与单测分开统计。原始日志路径和逐组 SHA-256 见 `work112/checks.csv`，原件在 `work112/checks/<模式>/<模式>.log` 或 `work112/checks/from-<版本>/upgrade/upgrade.log`。

| 类别 | 模式与通过记录 |
| --- | --- |
| 打开原文和前沿 | originals 19、news 46 |
| 私人话题和会议 | topics 34、meeting 13、local-invite 13、topics-package 20 |
| 阅读与等待 | chat-protocol 37、chat 22、chat-package 16、todos 20、wait 22 |
| 协调、推荐和照看 | adapter 4、gate 32、tips 12、care 35、gate-package 15、care-package 18 |
| 提醒与界面 | issues 13、sync 37、reminders 33、ui 41、recovery 4、codex 7 |
| 其他原包界面 | todo-package 16、typing 10、alert-package 42、package 65 |
| 旧版直升 1.12.0 | 1.11.0 25、1.10.0 23 |

测试器单独存放。8 组原包界面测试分别使用独立解压目录，核对未发送正文跨收起恢复、待办、私人项目与偏好、协调管道、照看开关、未读保护、输入焦点以及完整一分钟的计时与恢复。两条升级均保留原有轮次、精确有效时间、语言、手记、待办编号、照看和推荐偏好。1.11 的项目编号、别名下的提醒与自选邀请保留，1.10 直升没有创建私人资料。两者都不自动关注前沿。

另用旧包的 Core DLL 分别生成已关注和未关注两份离线偏好，验证本次 DLL 读取后保留静默、上次邀请、链接和批次摘要，1.11 的轮换序号也保留。没有凭旧摘要还原卡片标题。四个组合单列，见 `work112/verify-subscription-format.ps1` 和 `work112/subscription-format/from-<版本>/offline.log`。桌面测试记录为 1920 × 1080、可用 1920 × 1032、96 DPI。另存 40 张离屏截图，其中故意包含混有指令的虚构标题，未执行其内容。

复现 1.12 的新增检查时，每组使用不同的空白目录。`$driver` 指向桌面测试器，原包测试与前版升级均从 ZIP 另外全新解压。开链接与复制都使用测试器中的替身。

~~~powershell
dotnet $driver originals "$lab\originals"
dotnet $driver news "$lab\news"
dotnet $driver upgrade "$lab\from-1.11.0\upgrade" $old111Exe $newAExe
dotnet $driver upgrade "$lab\from-1.10.0\upgrade" $old110Exe $newBExe
~~~

累计 bundle 以已发布的 1.10.0 `de1611ce47d83d00079692eb9ac425df0fa13975` 为唯一前置，共两个只改 Windows 的提交。在仅有该基线历史的临时裸仓中检查 `git bundle verify`、本地导入、`git fsck --full`、提交号、Windows 目录树和 `git diff --check`。原件见 `work112/bundle-<短提交号>.log`。

## Windows 1.11.0 x64 本地试用 · 2026-12-29

`windows/private-topics` 从 1.10.0 的 `windows/wait-reading` 提交 `de1611ce47d83d00079692eb9ac425df0fa13975` 独立接续，只改 Windows。对照 [Mac 3.15.0](https://github.com/Sealdot/focus-garden/releases/tag/v3.15.0) 和 [babeaf2 源码](https://github.com/Sealdot/focus-garden/commit/babeaf2ece06d4d8ee3b0437bb8036066176954b)，重点看 ComputerCare、WaitingIdeas、WaitingGuide、PetEnvironment、LocalActivity 和 DevinAllowance。见[差距表](ALIGNMENT.md)和[试用说明](TRIAL.txt)。本次仅做本地候选。1.10.0 冻结包、累计 bundle 和分支保留，发行由 Mac 端负责。

**下一步**　在独立测试机的普通用户会话复核真实锁屏、显示器休眠、会议计时跨睡眠、系统免打扰和多屏缩放。若有专用测试账号及授权，才复查真实订阅、额度和公开前沿源。Devin 暂缺获准的本机接口，未读取会话库、解析用量界面或接入真实账号。

### 从三个入口试用

- **更多 → 照看电脑**　持续压力出现后，点「问 Codex · 先看现象摘要」。只列现象，恢复后可用最近一次的单个类别。不附数值、任务、应用、路径或整段记录。用户可编辑、取消、明确确认发送，沿用 1.10 的订阅、额度与临时无工具会话检查。旧草稿先确认取舍。清空记录或关闭照看也清除相应聊天。无法撤回已发请求。
- **更多 → 陪我等 AI → 聊点自己的**　兴趣、项目别名各最多 12 条，名称最多 30 个 UTF-16 代码单元。每个项目可留一条 160 单元以内的提醒。首页选中待办后手动关联，同一资料库最多 512 个待办编号。重新选中时可核对上次提醒。手动从纸条填入还需另存，反向复制只填空白纸条。逐项删除清除对应关联和聊天，已另存的副本保留。明文存入本机 `Data/topics.json`，原子替换，不轮存备份。保存失败时显示重试，退出后旧文件可能仍在。
- **等候邀请**　练习在本机轮换。可以优先、暂停、恢复或删除。邀请独立默认关闭，不授权联网、任务来源、通知或聊天。与前沿共享等待批次、半小时冷却和今天安静。两者都开时前沿优先。只开自选邀请不会拉取前沿。气泡不写私人内容。通用项目练习不附别名或提醒，只有单独点选才会把提醒放进可编辑预览。
- **更多 → 会议免扰**　手动设置 30、60、120 分钟，可在首页提前结束。与暂停提醒独立，静默所有时景气泡，保留未读、待确认与排队，专注继续。到期或退出解除。不申请日历或麦克风权限，不改 Windows 设置。

### 重任务管道兼容性

服务端管道所有者为 User，拒绝远程并保留原用户访问限制。[.NET 10.0.16 客户端](https://github.com/dotnet/runtime/blob/v10.0.16/src/libraries/System.IO.Pipes/src/System/IO/Pipes/NamedPipeClientStream.Windows.cs#L187-L199) 在 CurrentUserOnly 下比对令牌 Owner。当 Owner 是组时，即使双方 User 相同也可能拒绝连接。1.11 在卡片、[接入指南](WORK-GATE.md)、模块和测试诊断补充同一普通用户启动提示。模块缺少 CurrentUserOnly 或令牌不匹配时在排队前停止。示例目录与版本无关。

协调方反馈的 1.10.0 CI 记录中，运行 52458131971 出现管道拒绝。运行 52458482647 确认默认令牌 Owner 不等于 User，换普通用户后同一构建 gate 的 28 条检查通过，272 个文件匹配。本机仅确认当前进程 Owner 等于 User，使用真实管道和模块，没有构造提权会话、修改系统策略或在托管运行器复测 1.11。

### 构建和交接

Windows 11 x64 26300，PowerShell 7.6.9，.NET SDK 10.0.405，win-x64 自包含运行时 10.0.16。使用 `Local\SealdotWindowsBuild_1229` 互斥，复查已有进程和资源，低优先级串行构建。主程序、测试器均 0 警告、0 错误。未打开可见界面，不用个人数据，未触发外部工作或模型。英文和中文卡片均已做离屏检查。

`GARDEN-WIN-SYNC-1229/review111` 存 ZIP、校验文件、干净解压目录、离屏截图和以 `de1611ce` 为唯一前置的增量 bundle。原件在 `work111`。包内共 272 个文件，逐项核对归档与解压副本，不含 Data、测试器、符号或日志。清单 `final-files.tsv` 按相对路径排序，以斜线分隔目录。每行路径、制表符、小写 SHA-256，UTF-8 无 BOM，以 LF 分行，结尾无换行。

| 文件 | SHA-256 |
| --- | --- |
| FocusGarden-Windows-1.11.0-win-x64.zip（70,612,815 字节） | `9d70de6cbd823082a0739f2886adc613f905508d16cbae8a84147c0f139fe011` |
| final-files.tsv | `ed3d71774719d24f3e585375234957a7b3f76d923081553660c0b1c7bd357443` |
| FocusGarden.Windows.exe | `dcccf77b2f84127aca1fadb6e68d5d396bb0cf22f0e5e589f6e0eb451588b678` |
| FocusGarden.Core.dll | `17a1194d8acf668032b3bb5c8887e2e3ca8ddd33973e343677867bb0c3ed2af1` |
| FocusGarden.Windows.dll | `ef0e7af6fcbc6040507a6a5a4ad6a31d4ca6943e39ab2f02e90245a95bc03ac3` |
| GardenGate.psm1 | `da7d4ed0cbf50c8d4cd5a45db59761f6424a6a431f1c5a86d651f5f4329c846d` |

`final-build.log`、`final-audit.log` 和 `final/tests/core.trx` 记录本次正式构建与单测。187/187 通过，无跳过。开发时修正了同名的 WPF 控件和一条比较两个独立空实例的测试断言。桌面测试器使用本次 ZIP 对应的两个应用 DLL。空白环境验证商店版 Codex 建立隔离会话，未提交模型轮次。问答与用量用替身，前沿为离线源，压力和会议到期为合成样本与可控时钟。

**31 组桌面与本地协议检查，692 条 PASS**。每组首条为私有桌面验证，合计 31 条，其他 661 条。每条是断言或等待条件的成功记录，与单测分开统计。原始日志路径和逐组 SHA-256 见 `work111/checks.csv`，原件在 `work111/checks/<模式>/<模式>.log` 或 `work111/checks/from-<版本>/upgrade/upgrade.log`。

| 类别 | 模式与通过记录 |
| --- | --- |
| 私人话题和会议 | topics 34、meeting 13、local-invite 13、topics-package 20 |
| 阅读与等待 | chat-protocol 37、chat 22、news 25、chat-package 16、todos 18、wait 21 |
| 协调、推荐和照看 | adapter 4、gate 28、tips 12、care 35、gate-package 15、care-package 18 |
| 提醒与界面 | issues 13、sync 37、reminders 33、ui 41、recovery 4、codex 7 |
| 其他原包界面 | todo-package 16、typing 10、alert-package 42、package 65 |
| 旧版直升 1.11.0 | 1.10.0 22、1.9.0 20、1.8.0 18、1.7.0 17、1.6.0 16 |

原包实测新装默认不采样，开启后可取得整机物理内存、系统卷和真实间隔的 CPU 读数。重启还原开关，停用后正常退出。计时原包完成一条有效时长 60 秒的记录，重新打开没有重复。五个旧包分别创建独立合成资料，直升后核对语言、手记、暂停轮次与有效时长、提醒和已有开关。1.9 和 1.10 保留待办编号，1.10 另核对新入口未擅自授权。33 张截图在 `review111/screenshots`。

另用 1.10 原包的 Core DLL 在独立加载环境中各写一份关注与未关注的 `frontier.json`，再用 1.11 的 DLL 读取。静默与冷却时间、已读与批次摘要保留，新引入的轮换序号为零。未授权本机邀请，未生成话题文件。原件见 `work111/subscription-format/offline.log`，复查脚本为 `work111/verify-subscription-format.ps1`。这两份离线样本单列，不计入上述 PASS。

为每一组准备不同的空白目录。`$driver` 指向桌面测试器，原包测试与前版升级均从 ZIP 另外全新解压。以下新增模式沿用后文同样的私有桌面要求。

~~~powershell
dotnet $driver topics "$lab\topics"
dotnet $driver meeting "$lab\meeting"
dotnet $driver local-invite "$lab\local-invite"
dotnet $driver topics-package "$lab\topics-package" $freshExe
dotnet $driver upgrade "$lab\from-1.10.0\upgrade" $oldFreshExe $newFreshExe
~~~

`work111/old-hashes.csv` 记录五个旧包的复核结果。1.10.0 的 ZIP、272 文件清单、Windows 目录树、分支、150781 字节累计 bundle 均与冻结记录相符。1.11 增量验包在仅有 1.10.0 历史的临时裸仓中执行，参见 `work111/bundle-<短提交号>.log`。

## Windows 1.10.0 x64 · 2026-12-29

[下载与版本说明](https://github.com/Sealdot/focus-garden/releases/tag/windows-v1.10.0) · [SHA-256](https://github.com/Sealdot/focus-garden/releases/download/windows-v1.10.0/SHA256SUMS.txt) · [Windows 源码](https://github.com/Sealdot/focus-garden/commit/de1611ce47d83d00079692eb9ac425df0fa13975)

[GitHub Windows 构建](https://github.com/Sealdot/focus-garden/actions/runs/52458482647)使用下方验收版本的源码。公开 ZIP 与原机 ZIP 的压缩元数据可以不同。两者的 272 个文件使用相同的相对路径，每个文件内容的 SHA-256 一致。

| 下载校验 | SHA-256 |
| --- | --- |
| [GitHub Windows 1.10.0 ZIP](https://github.com/Sealdot/focus-garden/releases/download/windows-v1.10.0/FocusGarden-Windows-1.10.0-win-x64.zip) | `9211762c96a088ac9d502e2c2288341742eb565a22effb086157d2d9295dd2e3` |
| 272 个文件的总清单 | `05fff3ff3e106a3551933dd9f2c21bc55b5c4e28ae60ddeaf4d9ab8b89a00638` |

**本机协调兼容性**　[首次验证](https://github.com/Sealdot/focus-garden/actions/runs/52458131971)中，托管运行器默认身份在连接命名管道时未通过同一用户检查。复测日志显示运行器默认令牌的 Owner 与 User 不同。使用相同程序和普通用户在临时 Windows 环境独立复测通过。不要关闭同一用户限制。请在同一普通用户下使用应用和接入模块。若遇连接失败，请先在原工具确认任务状态。随包示例的目录需要替换为本次实际解压目录。

### 原机开发与验证

`windows/wait-reading` 基于保留的 `windows/todo-wait` 提交 `03c6040b457e74f2b5ca26d387d8e839b3b8cb02`。仅 Windows 目录。按 [babeaf2 的等待页说明](https://github.com/Sealdot/focus-garden/blob/babeaf2ece06d4d8ee3b0437bb8036066176954b/docs/mac-ai-wait.md)、WaitingGuide.swift、WaitingCard.swift、WaitingIdeas.swift、FrontierNews.swift 和 CodexStatusReader.swift 对照。开发时未改动用户的工具设置。详细入口见[试用说明](TRIAL.txt)，未覆盖范围见[差距表](ALIGNMENT.md)。

**下一步**　在独立 Windows 测试环境复核系统免打扰、锁屏、屏幕休眠、多屏和读屏操作。后续若获准联网验证，优先复核三个公开源的可用性，以及商店版 Codex 在专用测试订阅上的授权与额度回执。此次不使用真实订阅，不调用模型。私人兴趣、项目记忆、照看摘要问答、Devin 接入及 Mac 平台专用功能未补齐。

### 使用和边界

- **本地聊天**　更多 → 陪我等 AI → 聊一句。查看、编辑全部正文后逐条确认。首页仅有返回入口，收起后恢复草稿、预览编辑和滚动位置。新回答从本轮问题开始。结束陪等保留已有对话的追问。清空、切换文章和退出丢弃旧对话。内存保留最近四轮，按剩余空间取最近两轮中未改写的节选。总长按最终正文计算，最多 3200 个 UTF-8 字节。超长交回用户编辑。发送后关闭只停止本机等待，无法撤回已发请求。
- **Codex**　仅从 Windows 商店包定位 CLI，通过 [App Server](https://developers.openai.com/codex/app-server/) 私有标准输入输出使用原有 ChatGPT 登录。每次确认单独创建连接，限制为 ChatGPT 方式，不继承 API 密钥，不调用登录接口，不允许提供方或模型回退。两次核对身份、订阅方案、普通用量许可和非空额度窗口。无法核实则停止。前后检查挂钩列表。要求临时目录、无历史、无工作区或项目、空工具、禁用环境、无指令来源、只读及禁止沙盒联网的回执。上游接口不兼容、工具请求、账号变动、额度不足、失联时保留草稿，不重发，不将中间输出当成最终回答。
- **协议证据**　本机商店 CLI `0.180.0-alpha.5.1` 支持实验字段 `isolatedDynamicTools` 及空工具数组。在空白主目录、临时凭据和不可达代理下，仅做本地会话建立验证，未发模型轮次。没有测试账号，无法核实实际订阅与后端普通额度许可。账号和配额响应、输入、回答、失联与拒绝路径均来自隔离替身。应用内没有样例回答。不能据此宣称真实订阅问答已实测。
- **AI 前沿**　单次浏览和关注分离。只取三个固定公开列表，拒绝跳转和 Cookie，标题和资料只作不可信文本。按标题选 14 天内的技术内容，UTC 日期，列表在内存复用 4 小时，自动失败后至少等 15 分钟。只有用户确认才会发出带公开资料的提问。关注状态、静默与上次邀请时间、等待批次摘要、最近 80 条链接摘要保存在 `Data/frontier.json`。撤回立即停用，清空当前摘要。原子保存的备份可能保留旧值。
- **邀请**　手动等待优先，接入轮次要求最近一次来源检查不足 45 秒、可用且进行中、状态更新不足一小时。满 5 分钟且空闲 30 至 150 秒，重叠等待批次一次，至少间隔半小时，短暂空批容忍 25 秒。读取前后复查同一等待和安静条件。今天安静到本地午夜，可提前恢复。专注、通知静音、桌宠隐藏或穿透、卡片、待确认、最近 90 秒消息、繁忙、系统不便通知等优先。Windows 用输入桌面和通知状态做保守判断，未接入独立会议识别。只用离线源验证，未访问真实新闻列表。

### 原机试用包和原件

Windows 11 x64 26300，.NET SDK 10.0.405。命名互斥 `Local\SealdotWindowsBuild_1229`，低优先级、单节点构建，检查其他进程后错峰。只用永不切到前台的私有桌面、合成轮次和独立解压目录。未使用真实用户资料、授权配置、账号或额度。主程序和测试器构建均 0 警告、0 错误。目录 `GARDEN-WIN-SYNC-1229/review110` 存放 ZIP、校验文件、干净解压副本、离屏截图和前置提交为 `18028ce` 的累计 bundle。测试原件保存在 `work110`。

| 对象 | SHA-256 |
| --- | --- |
| 原机验收 ZIP（70,595,378 字节） | `72e196ceb90d8abcc62b3df5c34b276573589819d0dc7ce211ca4b4366d94db1` |
| final-files.tsv | `05fff3ff3e106a3551933dd9f2c21bc55b5c4e28ae60ddeaf4d9ab8b89a00638` |
| FocusGarden.Windows.exe | `4b55f133d437d1c8258f049ab82dd79a1a5c522aef1569b1eb42998d358f1d7b` |
| FocusGarden.Core.dll | `ad9a1b2efe48aa81372322234b4a492f7da5e00e29bc18659fb307b266160225` |
| FocusGarden.Windows.dll | `a7b5b2c1a194143c809997ec77e08252b8ffd65aff6bb2211f8436e5aae6c332` |

`final-build.log` 记录构建和归档，`final-audit.log` 记录 ZIP 逐项验证。共 272 个文件，含运行时和使用说明，无 Data、测试器、符号或日志。`final/tests/core.trx` 单元测试 171/171 通过，无失败和跳过。开发阶段曾将 1000 个汉字加短资料误判为超过 3200 字节，现已按实际 UTF-8 长度核对，并保留 3200 / 3201 的固定边界验证。

以 `work110/checks.csv` 的逐组相对路径和 SHA-256 为准。**26 组桌面与本地协议检查，590 条 PASS**，其中 26 条是组首的私有桌面隔离验证，其他 564 条。每条均为测试器断言或等待条件记录，不能与独立单元测试数相加。只统计下表列出的成功运行。原始日志在 `work110/checks/<模式>/<模式>.log` 和 `work110/checks/from-<版本>/upgrade/upgrade.log`，待办原包例外见下方。

| 分组 | 通过记录 |
| --- | --- |
| 新增阅读、协议与前沿 | chat-protocol 37、chat 22、news 25、chat-package 16 |
| 既有待办和等待 | todos 18、wait 21 |
| 照看、推荐、重任务 | adapter 4、gate 28、tips 12、care 35 |
| 提醒、主界面和恢复 | issues 13、sync 37、reminders 33、ui 41、recovery 4、codex 7 |
| 其他原包界面 | todo-package 16、gate-package 15、care-package 18、typing 10、alert-package 42、package 65 |
| 原版直接升级至 1.10 | 1.9.0 共 20、1.8.0 共 18、1.7.0 共 17、1.6.0 共 16 |

`work110/checks/todo-package/todo-package.log` 保留首跑失败。当时测试器在 UI 自动化点击后固定等待 150 毫秒便读取空列表，稍后磁盘上已有正确的唯一合成条目。只改测试器，等待文件提交与下一页控件出现，不重复点击。用 `-p:BuildProjectReferences=false` 单独编译测试器，核对同包 DLL 与 ZIP 哈希，另行全新解压后通过。原件为 `work110/retry-build.log` 和 `work110/retry/todo-package/todo-package.log`。计时原包核对单条精确 60 秒记录及重启不重复，升级用例检查暂停状态和原轮次编号、语言、提醒选择与有效时长，另从 1.9 确认待办编号保留。

`work110/old-hashes.csv` 保存四个升级原包的复核摘要。

上一轮 1.9 的 `work19/checks.csv` 有 **21 组**，按引用日志的原始 PASS 行核验为 **468 条**。每组首行验证私有桌面，共 21 条，剩余 447 条。已复查旧 ZIP 和累计 bundle 的 SHA-256，与交付记录一致。

按下方 1.8 的方式先准备桌面测试器，并用实际发布目录中的两个 DLL 替换测试目录的应用程序集。各模式使用不同的空白目录。原包界面测试和升级每次重新完整解压，在独立中文与空格路径运行。以下是此次新增模式的复现命令。禁止向真实服务发送测试提问。

~~~powershell
dotnet $driver chat-protocol "$lab\chat-protocol"
dotnet $driver chat "$lab\chat"
dotnet $driver news "$lab\news"
dotnet $driver chat-package "$lab\chat-package" $freshExe
dotnet $driver upgrade "$lab\from-1.9.0\upgrade" $oldFreshExe $newFreshExe
~~~

累计交接从 `18028ce04ffbcb517851813bcc73b4bd951e08ca` 开始。以该提交为唯一前置条件，在只装有此前置历史的临时裸仓中执行 `git bundle verify`、本地导入、`git fsck --full` 和文件树比对。复核点为分支 HEAD、Windows 树与每个新增提交仅涉及 Windows 目录。日志文件名为 `work110/bundle-<短提交号>.log`。

## Windows 1.9.0 x64 本地候选 · 2026-12-29

独立分支 `windows/todo-wait` 基于 `windows/work-gate` 的 `90279249203657bdf24ae400b7cec0013de7f484`，保留 1.7、1.8 分支与试用包。继续按 [Mac 3.15.0](https://github.com/Sealdot/focus-garden/releases/tag/v3.15.0) 和 [babeaf2](https://github.com/Sealdot/focus-garden/commit/babeaf2ece06d4d8ee3b0437bb8036066176954b) 的源码对照。未修改 Mac、服务端、真实账户或工具配置，无发布、上传或调度。使用范围见 [TRIAL.txt](TRIAL.txt)、[接入说明](WORK-GATE.md) 和[逐项差距](ALIGNMENT.md)。

**下一步**　在专门的干净 Windows 环境验证完整的系统免打扰、休眠与多屏，检查公开源在实际网络下的可用性。若继续接入模型，要先设计逐条预览和明确发送，使用专门的测试账号验证取消和追问。测试不用个人历史或现有任务。

### 功能边界

- **待办和续做**　`Data/todos.json` 单独原子保存，损坏时不覆盖原件，也不阻塞专注。列表、手动粘贴、同名独立条目、改名、下一步、做完和重新打开。优先接续手动指定项，再选实际投入过时间的未完成项。用本地编号关联专注、纸条或一轮验收，旧记录不回写。选中只填入首页，默认不把标题写入专注记录。有效时间扣除暂停。
- **陪等**　独立单调计时，可写纸条或选择跟随已有的一轮。结束不取消任务、不取消已明确选择的完成提醒。纸条和问题草稿在内存中保留到结束或退出。主动转存的核对项不影响受保护未读，按来源和轮次防重，关闭来源不删除待办。
- **阅读与问题**　问题草稿可自行复制，未接入模型或多轮聊天。点选才读两个固定的 Hugging Face 公开地址，拒绝跟随跳转、禁用 Cookie、限定响应大小。筛选 14 天内的原文，4 小时以内复用。只在内存中处理。不主动订阅或发送问题。单元和桌面测试均使用本地替身，没有在线核验或请求个人账号。
- **来源与照看**　可暂停气泡 30 分钟、手动检查开启的来源和重试查询失败的额度。没有启用的新来源不会随检查打开。照看记录仅保存最近一天内至多 20 次状态变化，卡片显示三条。清空记录不改压力和计时。关闭清空。协调协议和 1.8 一致。

### 试用包与证据

本机目录 `GARDEN-WIN-SYNC-1229/review19` 保留未签名 ZIP、校验文件、未启动的解压副本、离屏图片和以 `18028ce` 为唯一前置提交的增量包。单独的 `work19` 保存原件。复用 1.6 的清单算法，逐文件比对 ZIP、发布目录和干净解压副本。共 272 个文件，无 Data、符号或意外日志。SHA-256 如下。

| 对象 | SHA-256 |
| --- | --- |
| FocusGarden-Windows-1.9.0-win-x64.zip（70,563,257 字节） | `14007d293d9f2ce14340350eb8bd8d4f0d7968cf1f08c99db7c4bad76c1bc6d0` |
| final-files.tsv | `e9d70faa574a4f06776f2ac1b13abbc888f26f56fd25baead994eff7c1793868` |
| FocusGarden.Windows.exe | `1d91037efd7e93aa03925ec33c6d8f64b32283be05a35c8f8b64105849b520e8` |
| FocusGarden.Core.dll | `51f681a797e0d942c782e16dd8849a3b9c7144e6acd85ca6f1c40116e7837997` |
| FocusGarden.Windows.dll | `5c91a771aed4794ac0d777c60853af967409d156b23bbccfedd3e0dd1a537f27` |

使用 Windows x64、.NET SDK 10.0.405、低优先级单节点构建。重活与其他项目共享命名互斥，检查既有编译后串行运行。主程序与测试器零警告零错误。只计本轮最终构建，`work19/final/tests/core.trx` 有 150 项通过，0 失败，0 跳过。构建与归档记录为 `work19/final-build.log`、`work19/final-audit.log` 和 `work19/final-files.tsv`。

1.9 共 **21 组**桌面检查，按原始日志统计 **468 条 PASS**。每组首行各有一条私有桌面隔离验证，共 21 条，其他检查 447 条。计数、日志相对路径和各自的 SHA-256 存于 `work19/checks.csv`。原件在 `work19/checks/<模式>/<模式>.log` 和 `work19/checks/from-<版本>/upgrade/upgrade.log`。完整计时采用下述复跑原件，首轮失败的部分检查未计入。

| 组别 | 通过项 |
| --- | --- |
| 新增待办与陪等 | todos 18、wait 20 |
| 协调、推荐和照看 | adapter 4、gate 28、tips 12、care 35 |
| 提醒、界面与恢复 | issues 13、sync 37、reminders 33、ui 41、recovery 4、codex 7 |
| 中文与空格目录，分别解压 | todo-package 15、gate-package 15、care-package 18、typing 10、alert-package 42、package 65 |
| 旧版直接升级至 1.9 | 1.8.0 共 18、1.7.0 共 17、1.6.0 共 16 |

原包计时初测在约第 45 秒遇到测试器读取 focus.json 与应用原子替换文件时的共享冲突。保留 `work19/checks/package/package.log`。只修改测试读取器，允许替换并重试临时共享错误。测试器以 `-p:BuildProjectReferences=false` 重新编译，仍用同一哈希的 ZIP 全新解压。复跑原件 `work19/retry/package/package.log` 通过，包括单条精确 60 秒到点、重开不重复、暂停与早停。其余模式不使用这段读取器。

按下方 1.8 章节的打包和测试器准备方式，使用 1.9.0 目录，单独解压每次试用。继续跑 1.8 各模式，并增加下列模式。升级的两个参数分别为旧版、新版全新解压的 EXE。每轮旧程序在隔离桌面创建虚构资料，仅向全新的测试目录复制。

~~~powershell
dotnet $driver todos "$lab\todos"
dotnet $driver wait "$lab\wait"
dotnet $driver todo-package "$lab\todo-package" $freshExe
dotnet $driver upgrade "$lab\from-1.8.0\upgrade" $oldFreshExe $newFreshExe
~~~

线上新闻、模型、真实额度、第三方生产任务、跨主机/账户访问、系统睡眠和自然高压均未验。屏幕图来自 WPF 离屏渲染，无法替代实体键鼠、缩放、多屏、屏幕阅读器和真实通知区域检查。

## Windows 1.8.0 x64 本地候选 · 2026-12-29

从干净的 `windows/computer-care`（`c741b78`）建立独立分支 `windows/work-gate`，只改 Windows。保留 1.7 原包与分支。按 [Mac 3.15.0](https://github.com/Sealdot/focus-garden/releases/tag/v3.15.0) 和 [3.15.1 源码](https://github.com/Sealdot/focus-garden/commit/babeaf2ece06d4d8ee3b0437bb8036066176954b) 实现 [功能对照表](ALIGNMENT.md) 中的首批项目。当时的公开版为 1.6.0。未改真实配置或助手权限，未上传、打标签或发布。

**下一步**　优先推进本地待办、跨轮续做、独立陪等和核对项转存。保留项目锁和原工具执行边界。真实跨主机/账户、长期压力、系统休眠和生产端接入需单独的受控环境。

### 试用和验收

本机目录 `GARDEN-WIN-SYNC-1229`。交付目录 `review` 含未签名 ZIP、校验文件、无 Data 的干净副本、离屏截图和从 18028ce 起的 Git 增量。解压后见 README.txt 和 [WORK-GATE.md](WORK-GATE.md)。SHA-256 如下。

| 对象 | SHA-256 |
| --- | --- |
| FocusGarden-Windows-1.8.0-win-x64.zip（70,538,071 字节） | `64a3af0cff31cba6c735b607e123e9909a28b747e559df8e4bebdbc64c703d12` |
| 272 文件总清单，算法同 1.6 | `4f68a14dd6bf92863befe44187a83249f21f0e28598a9480a2889a6058c1f2e2` |
| FocusGarden.Windows.exe | `527379a73d9972ab47c4d287f50e0a52da2e561f3a6a767fe30f8d86fe413454` |
| FocusGarden.Core.dll | `65fd78dd5719fc9852ad7e1da435a3e06cd14d5d1ec40c07bfc0901ba2b705d6` |
| FocusGarden.Windows.dll | `1ed64a185c1a4387a66ebfd3e2c47bd90f12fe9e1ade7873e2d5fb73e7d5ca74` |
| GardenGate.psm1 | `01662e7632bc99b70d3e4a4413e9d786400a67bf7d3b6221d0a30f1cc334a8b8` |

真实 Windows x64，.NET SDK 10.0.405，PowerShell 7。低优先级、单节点、重活持有本机互斥。测试资料全部临时生成。先前试制包的说明书入口已修正，以下只计 `work/final` 的结果。原件见 `work/final-build.log`、`work/final/tests/core.trx`、`work/final-files.tsv`、`work/final-audit.log`、`work/checks/<模式>/<模式>.log` 及 `work/checks/from-<旧版>/upgrade/upgrade.log`。

- Release 主程序、桌面测试器各零警告零错误。核心 137 通过，0 失败，0 跳过。ZIP 各文件解压流与发布目录哈希一致，核对清单、路径、试用说明、调试符号及应用常见敏感标记。
- **桌面计数**　共 268 项通过，其中 14 项为私有桌面隔离检查。按原始日志每一行 PASS 计。gate 28、tips 12、adapter 4、care 32、issues 13、sync 36、reminders 33、ui 41、recovery 4、codex 7，中文空格路径 ZIP 的 gate-package 15、typing 10，原包 1.7.0 → 1.8.0 共 17、1.6.0 → 1.8.0 共 16。迁移只复制旧版程序在空目录写出的测试资料，核对语言、暂停时长、手记、每轮提醒、照看状态和新项默认关，结束后只存一次。旧版 1.4 及之前的验收沿用历史记录。
- **协调**　桌面 gate 使用真实同用户管道，注入压力状态和虚构操作。adapter 用随包模块和进程内测试对象，验证申请、确认、启动、心跳、完成。gate-package 在从 ZIP 解压的程序中验证预留、排队、确认和交还。未启动任何外部生产任务。普通连接无计算机名时仍可使用，由创建管道时的本机限制和用户 ACL 控制范围。跨主机拒绝未做实机互联。
- **不打扰**　tips 在隔离桌面用可控时间、输入空闲和通知状态验证。typing 验隔离编辑器，真实桌面焦点、会议、实体键鼠、屏幕阅读器、多屏及缩放仍待验。Codex 仅读取合成资料，额度用测试回复。未使用真实会话和登录。

### 复现增量

按 1.7 章节准备 SDK、空目录、Release 驱动与同包两个 DLL。每个模式独立运行，先确认没有其他试用版实例。以下变量分别指全新构建目录、测试器 DLL、空测试根目录和单独解压出的程序。不要向真实资料库传参。

~~~powershell
.\Build-Trial.ps1 -Output $out
dotnet $driver gate "$lab\gate"
dotnet $driver tips "$lab\tips"
.\tests\Test-GardenGate.ps1 -Driver $driver -Module "$out\FocusGarden-Windows-1.8.0\GardenGate.psm1" -Output "$lab\adapter"
dotnet $driver gate-package "$lab\gate-package" $freshExe
dotnet $driver upgrade "$lab\from-1.7.0\upgrade" $oldFreshExe $newFreshExe
~~~

## Windows 1.7.0 x64 本地候选 · 2026-12-29

从干净的 `windows/alert-sync`（`18028ce04ffbcb517851813bcc73b4bd951e08ca`）建立 `windows/computer-care`，只修改 `Windows/`。核对 [Windows 1.6.0](https://github.com/Sealdot/focus-garden/releases/tag/windows-v1.6.0)（`39bf3e4`）和 [Mac 3.15.0](https://github.com/Sealdot/focus-garden/releases/tag/v3.15.0)（`f7fe027`），两个标签下的 Windows 树均为 `d22d138200aca638f275199d645fea48de104633`。与本地基线的 `41e428d46907affce997d5a54cefea1fa872dc78` 逐项比较，仅 Windows 的 README 和 STATUS 含发布文档差异，源码、测试、打包脚本一致。未合并主线、推送、打标签或发布。

**下一步**　在专用机器复核真实锁屏、睡眠唤醒、全屏和输入期间的提示时机，观察自然持续压力下的节流与恢复。在多屏、不同缩放和辅助技术环境复核「知道了」的导航与可读性。不要用个人任务或登录凭据做测试。

### 本地试用包

完整解压到新目录，运行 `FocusGarden-Windows-1.7.0/FocusGarden.Windows.exe`。自带 .NET 桌面运行时，未签名。试用与升级见 [TRIAL.txt](TRIAL.txt)。本机验收目录为 `GARDEN-PC-CARE-1229`，其中 `review` 留存 ZIP、校验文件和干净解压副本，`review/screenshots` 留存隔离截图，`work` 留存测试日志与候选构建。每次实跑都使用单独的解压目录。

| 对象 | SHA-256 |
| --- | --- |
| FocusGarden-Windows-1.7.0-win-x64.zip（70,510,732 字节） | `6da62178ba7ceec570f5278a040850edf91b2ce6831f2b2bee589d13112aef36` |
| 270 个文件的总清单，沿用下方 1.6 的算法 | `9c3711f8f68aba62931594e7c491c95003d3062c1da6e78f16cbba4b03f520da` |
| FocusGarden.Windows.exe | `a28a6d932b3204bb2679053acd2c64c42d5eddb2170fe140b2b8037ee1b9c37b` |
| FocusGarden.Core.dll | `368957149076f7ba4acceb27d94ca5534f47e57301874e0fbaedccfd99e99690` |
| FocusGarden.Windows.dll | `338493d36ef40ad23dcb0cf86a091cd597fafc501671ed0decc934be1226a4d6` |
| README.txt | `0bef0ba3fcfe02cda86a5767d1d384e4f4e89cc7965fb12a42b15b4a83d31864` |

### 照看电脑与任务提醒

- **单独开启**　爪印 → 更多 → 照看电脑。只在 `Data/reminders.json` 保存 `ComputerCare` 开关。旧文件缺省为关，保存成功才启动。单开照看不会启动轮次、脚本或额度查询。关闭即停止、取消、清空内存状态和恢复订阅。若关闭时写盘失败，本次仍停止，提示退出前重试，重开会读取上次保存的选择。
- **采样**　[ComputerCare.cs](src/FocusGarden.Windows/ComputerCare.cs) 在工作线程上串行读取 [系统时间计数](https://learn.microsoft.com/windows/win32/api/processthreadsapi/nf-processthreadsapi-getsystemtimes)、[物理内存](https://learn.microsoft.com/windows/win32/api/sysinfoapi/nf-sysinfoapi-globalmemorystatusex) 和 [Windows 所在卷的可用空间](https://learn.microsoft.com/windows/win32/api/fileapi/nf-fileapi-getdiskfreespaceexw)。约 15 秒一次，系统盘平时约 5 分钟一次，紧张时约 1 分钟。首个 CPU 样本仅作基线，多处理器组没有可靠整机值时显示横线。不枚举进程、不读应用、文件或输入内容，不存读数或发起网络请求。
- **持续与恢复**　[ComputerPressure.cs](src/FocusGarden.Core/ComputerPressure.cs) 要求 CPU 连续六个区间高于 90%，物理内存使用率至少 90% 持续一分钟，或系统盘两次真实低于 10 GiB 且间隔至少一分钟。任一成立即暂停栗子的循环动画，原有偏好、专注计时和任务提醒保留。涉及的指标均回落到 CPU 低于 75%、内存不超过 85%、系统盘至少 15 GiB 后再稳定至少一分钟。缺测不能确认恢复。间隔超过 25 秒或时钟回拨时重新建立基线。收到挂起消息后停采，自动恢复时重启已授权的检查。
- **提示**　首页独立一行，托盘文字显示动画减少，任务未读数不变。气泡让位于专注、浮卡、任务提示、隐藏、穿透、[最近 4 秒有输入](https://learn.microsoft.com/windows/win32/api/winuser/nf-winuser-getlastinputinfo)或 [Windows 不适宜通知](https://learn.microsoft.com/windows/win32/api/shellapi/nf-shellapi-shqueryusernotificationstate) 的情况。同一段压力最多弹一次，本次监测内两次压力气泡至少相隔 15 分钟。默认无恢复提醒，可选仅本次。恢复提示超过两分钟或负载再次升高就取消。
- **逐条处理**　首页或任务列表的「知道了 / Got it」绑定显示时的来源、会话、轮次、状态和时间。只改对应的失败或中断，保留其他未读及最近记录。待确认或有验收项的结果没有快捷按钮，仍需在详情明确处理。不会批准、重试或更改外部任务。

### 1.7 验收记录

Windows 11 26H2 x64，单屏 1920 × 1080，96 DPI。.NET SDK 10.0.405，Runtime 和 Windows Desktop Runtime 10.0.16。重型构建、单测与打包使用共享互斥锁和单节点构建。桌面测试均在从未切入的私有桌面，使用测试窗口、定向消息与 UI Automation。任务只用合成资料和独立的 Codex 测试目录，额度只用内存替身。

候选包的两份应用程序集与测试器加载的副本 SHA-256 一致。16 次隔离运行共记录 361 个 PASS，包含每次私有桌面隔离检查、四组升级及原包复跑，与 113 项 xUnit 单测分开计数。日志保存于本机 `work/acceptance/<用例>/<用例>.log`，升级日志在 `work/acceptance/from-<版本>/upgrade/upgrade.log`。

| 项目 | 本轮结果 |
| --- | --- |
| Release / W10 | 主程序和桌面测试器均零警告、零错误，xUnit 113/113。逐项核对 ZIP 中 270 个路径和内容，说明与 TRIAL.txt 逐字节相同。无 Data、测试记录或调试符号。应用程序集及说明未检出本机路径或常见凭据标记 |
| 照看电脑 | 候选程序集 `care` 32 项。保存失败、关闭再开启的迟到结果、忙时停动画、手动减少动态效果、专注照常走时和保存、输入与任务提示优先级、安静恢复与单次恢复提醒、模拟挂起与恢复、中文和英文均通过 |
| 单条处理与 W14 | `issues` 13 项、`sync` 36 项、`reminders` 33 项、`codex` 7 项通过。覆盖旧按钮、双击、待确认、带验收项的失败、其他未读和额度、重开、最近记录、关闭和异常 |
| 原包照看电脑 | 全新中文空格目录的 `care-package` 18 项通过。实际读取内存和系统盘，等待真实 CPU 区间，监测期间不重写设置，重开自动读新样本，关闭后保存成功 |
| 原包提醒 | `alert-package` 42 项通过。12 次普通成功零气泡零未读。先在列表点掉一条失败，待确认、中断和验收项都还在。对待确认提示点「仅标为已读」，再从首页处理单条中断，验收项仍在。重开无重放 |
| 原包 W01–W08 | `package` 65 项通过。检查单实例、跨进程点穿和拖动、模拟托盘、隐藏和找回、真实 60 秒计时。调用到发现保存共 62.32 秒，截止时间精确、仅落一笔、未弹卡。重开无重复，继续、暂停、提前结束和退出选择均保留应计时长 |
| 资源 W09 | 仅开启照看电脑，栗子可见且空闲，软件渲染，`care-load` 6 项通过。300.2 秒内采到 20 组真实读数。整个测试进程 CPU 时间增加 609 ms，按单个逻辑核计平均 0.203%。每 30 秒记录一次，工作集观测峰值 86.96 MiB、末次 83.17 MiB，句柄 476 → 480，期间最高 493。停止后读数清空。未单独测采样器净开销，未复跑关闭所有来源时空闲、专注和隐藏各 5 分钟的三组基准 |
| 升级 W10 | 分别使用 1.6.0、1.5.0、1.4.0、0.1.1 原机验收 ZIP 的独立副本，`upgrade` 各通过 15、15、12、12 项。保留合成任务、手记、暂停进度、语言、原有提醒模式，同一轮只按原有效时长结算一次，照看默认关闭 |
| 原有界面 | `ui` 41 项、`recovery` 4 项、解压程序 `typing` 10 项通过。跨进程测试编辑器保留合成输入。首页、计时和低额度的中文截图与原机 1.6 验收截图 SHA-256 分别相同 |

**平台和范围差异**　对照 [Mac 3.15 照看逻辑](https://github.com/Sealdot/focus-garden/blob/v3.15.0/App/ComputerCare.swift)，Windows 使用物理内存使用率，未提供 Mac 热状态、换出速率、压力历史或问答。没有 Xcode 与模拟器协调、排队、工具包或外部任务调度。尚无偶尔介绍功能、等待页多轮聊天、Devin 额度、账号切换识别、云同步、耳机切换或跨轮待办。M2 的独立咖啡计时、每日爪印与手动等待仍待开发。

**未测**　未接触个人任务或真实账号，未对其他工具发起任务。没有人为制造整机高压、低磁盘或操作系统休眠。实体键鼠、读屏、真实睡眠与锁屏、全屏与系统通知策略、Explorer 和 Win+B、多屏及物理 DPI 切换、其他机器和长期运行未验证。输入空闲和系统通知许可在压力测试中使用替身。未运行 Mac 工程。

## 1.6 历史验收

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
