# 时景 Windows · 本机重任务接入

在「更多 → 照看电脑」开启照看后，单独打开「安排重任务 → 协调本机重任务」。两个开关都默认关闭。仅在可信本机目录使用。程序不安装服务，不改助手、终端或项目配置。未接入的工作完全照旧。

请用同一 Windows 用户正常启动时景和 PowerShell 7，均不要选择「以管理员身份运行」。服务端只允许当前用户 SID 并拒绝远程连接。客户端保留 CurrentUserOnly 校验。[.NET 10 的管道客户端](https://github.com/dotnet/runtime/blob/v10.0.16/src/libraries/System.IO.Pipes/src/System/IO/Pipes/NamedPipeClientStream.Windows.cs#L187-L199) 会比对管道所有者与令牌的 Owner。提权或部分托管运行器的 Owner 可能是组，与实际 User 不同。此时模块拒绝排队。请换用普通用户会话，不要放宽 ACL 或修改策略。

## 试一次排队

在 Windows 本地固定盘的一个空目录打开 PowerShell 7，把第一行改为实际解压目录中的模块路径。模块和应用必须在同一目录，应用保持运行。这个样例只提交一条虚构请求，最多等两分钟。你可以在爪印里选择「留给我 10 分钟」、确认本次、取消预留，或在卡片点「取消排队」。样例一拿到候选位置就主动交还，不会编译或启动其他工作。

~~~powershell
Import-Module 'D:\Trial\FocusGarden\GardenGate.psm1'
$t = Open-GardenRequest -Project Fixture -Tool PowerShell -Operation build -Platform win-x64 -Configuration Release -TimeoutSeconds 120
try {
    $t.Id
    do {
        Start-Sleep -Seconds 2
        $state = Get-GardenDecision $t
        $state
    } while ($state -like 'wait|*')
    if ($state -eq 'ready') { Send-GardenReceipt $t return }
} finally {
    Close-GardenRequest $t
}
~~~

## 如何判断

- 卡片显示项目简称、工具、操作、平台和配置。先核对发起方和请求编号。「只排这次」仅对应此连接。选择「今天同类…」再确认后，限本 Windows 用户、当前安装、本地工作目录摘要及上述全部字段完全相同。请勿填写路径、账号、任务正文或密钥。
- 工具和项目为调用方自报的标签，不验证软件身份。时段只用于避让，任何时候都须保留原工具的权限检查、人员确认和项目锁。此处的许可不具备执行权限。
- 在本地午夜、失联（该范围）、暂停照看、关闭协调或退出时清除日授权，也可逐项撤回。关闭协调会取消等待并断开连接。断线后请先查看原工具，不能自动重发。已交出的时段或已经启动的工作由原工具负责。
- 等待原因包括尚未确认、预留、读数缺失或过期、系统不便打扰、CPU 或内存压力、系统盘空间不足、恢复观察、前项占用和失联待核实。短时高负载也会推迟放行。当前只协调这一份时景中主动接入的请求，同一时刻最多交出一个时段。
- 工具可选 PowerShell、Terminal、VisualStudio、MSBuild、Codex、Devin、Antigravity。操作为 build、test、publish、pack 或 analyze。平台为 win-x64、win-x86、win-arm64 或 AnyCPU，配置为 Debug 或 Release。建议使用固定的短项目名。期限为 1 至 3600 秒，默认 1200 秒。

## 接入原工具

1. 只为原工具中已获准的操作显式请求。保持工作目录不变。每 2 秒调用一次 Get-GardenDecision。收到 wait 表示继续等待，ready 只表示可以复核。等待期间可用 Send-GardenReceipt $t return 交还。
2. 原工具确认可启动后，立即调用 Confirm-GardenWindow $t。收到 wait 回到等待。只有收到 go 且紧接着 Test-GardenWindow $t 为真，原工具才可在该时段按自己的规则启动一次，时限最长 7 秒。放弃启动就交还。超过时限或有任何异常，停止使用该票据。
3. 确认确实启动后用 Send-GardenReceipt $t started 回报，运行时每 2 至 5 秒用 pulse 保持联系，结束后按真实结果发送 done 或 failed。超过 20 秒没有心跳，或时段内没收到启动回执，时景会标记失联。请核实已经空闲再解除占用。任何情况下都不要用时景的状态替代原工具的结果。
4. returned、expired、lost、通信异常和非预期回复都要停止等待。始终用 Close-GardenRequest $t 释放连接。失联时不推定成功、失败或未启动，不做重连重放。请在原工具管理已运行的工作。

每条请求只占用一个本机命名管道连接。Windows 拒绝远程客户端，访问控制限当前用户。仅交换标签、目录文本的 SHA-256、期限、随机编号和状态。无命令行、脚本或环境变量入口。队列、预留和日授权仅保留在内存，退出后不恢复。结束状态通常保留约两分钟。请勿在不受信任的目录导入模块。
