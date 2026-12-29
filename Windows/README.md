# 时景 · Windows 11 x64

[当前进度](STATUS.md) · [产品与交互](PRODUCT.md) · [技术与源码](PORTING.md) · [验收用例](ACCEPTANCE.md)

## Windows 1.10.0 试用版

[下载 Windows 11 x64](https://github.com/Sealdot/focus-garden/releases/download/windows-v1.10.0/FocusGarden-Windows-1.10.0-win-x64.zip) · [更新说明](../docs/releases/windows-v1.10.0.md) · [SHA-256](https://github.com/Sealdot/focus-garden/releases/download/windows-v1.10.0/SHA256SUMS.txt) · [上一版 1.6.0](https://github.com/Sealdot/focus-garden/releases/tag/windows-v1.6.0)

将 ZIP 完整解压到新的可写目录，运行 **FocusGarden.Windows.exe**。自带 .NET，未签名。升级时先退出旧版，备份 **Data**，把旧版 **Data** 复制到新程序旁再启动。保留旧目录，便于回退。

## 从托盘爪印开始

<p align="center">
  <img src="../docs/screenshots/paw/windows-wait.png" width="292" alt="陪我等 AI，写下核对项后可加入待办、提问或浏览公开资料">
  <img src="../docs/screenshots/paw/windows-todos.png" width="292" alt="我的待办，下一步和两轮专注的累计时长">
</p>

在首页输入任务后选「只记下来」，或在底栏点「待办」。清单支持手动粘贴、单条预览、下一步、有效时长和重新打开。最近五轮专注可以「留到下次」，回首页再点「接着做」。选中待办只填入本轮，开始计时由你确认。默认只保存本地关联编号，可选标题也写入记录。

「更多 → 陪我等 AI」单独计时、写纸条、跟随已有轮次。核对项可主动存为待办。等待不计入专注。

在同一页点「聊一句 · 问 Codex」，写好问题点「查看内容」。只有确认发送才使用本机商店版 Codex 的 ChatGPT 订阅。无法确认账号、可用额度或临时会话隔离时，保留草稿并说明原因。可收起，点首页「继续阅读」或「继续聊天」回到原处。对话只在内存保留四轮，发送上限 3200 个 UTF-8 字节，含最多两轮问答节选。前沿问答附上所选公开资料。无自动重试或 API 付费回退。本地仅验证了空账号的实际会话隔离和替身问答，真实订阅发送未验。

「看看 AI 前沿」可以「只看这一次」或「关注并看一条」。关注后，只有符合等待与安静条件才会主动邀请。可选「今天安静」或「取消关注」。打开页面、查看公开列表和收到邀请均不会发起模型请求。具体网络范围、留存与[差距](ALIGNMENT.md)见[试用指南](TRIAL.txt)和[接续记录](STATUS.md)。

在「更多 → 照看电脑」中单独开启检查。新装默认关闭，升级沿用原选择。栗子会看整机处理器、物理内存和系统盘空间。持续繁忙时先减少动画，等你方便时再提醒。可以选择「这次恢复时提醒我」。关闭立即停止并清空读数及压力记录。此功能离线运行，不控制其他任务。判定条件和关闭方法见[试用指南](TRIAL.txt)。

「更多 → 设置 → 功能建议」默认关闭。开启后只根据已有状态推荐。可以稍后、按项关闭或恢复。查看建议只打开设置。所有功能合计 72 小时最多一次。

「照看电脑 → 安排重任务」默认关闭。主动接入的工具用 [PowerShell 模块](Tools/GardenGate.psm1)排队。卡片对照 [Mac 3.15.1 源码](https://github.com/Sealdot/focus-garden/blob/babeaf2ece06d4d8ee3b0437bb8036066176954b/docs/mac-work-gate.md)。核对范围后选择只排一次或当天同类，可随时预留 10 分钟、取消等待或撤回当天同类。原工具决定是否执行并回报实际进展。使用同一普通 Windows 用户运行两个程序。请把[接入示例](WORK-GATE.md)中的路径换成实际解压目录。

<img src="../docs/screenshots/paw/windows-gate.png" width="292" alt="示例请求尚未启动，可只排这次或核对今天同类的范围">

左键爪印开始专注，右键爪印使用快捷操作，右键栗子直达桌面设置。任务提醒在「更多」里。所有来源默认关闭，不影响离线计时。

选择本机 Codex 或本机脚本后，普通成功只进入折叠的最近记录。需要等待某轮时，点「本轮设置」，选「完成时提醒」或写下验收项。待确认、失败和中断优先显示。切回「只提醒重要事项」会把未特别选择的普通成功移回记录。

失败或中断可在首页和列表点「知道了」，保留其他未读。待确认和带验收项的结果仍须进详情逐条处理，不代为批准。点气泡上的 × 或打开一条普通提醒，只把这一条标为已读。收起首页只清已展示的普通完成和额度轻提示。错过气泡、隐藏栗子或只看到了数量时，未读还在。

「Codex 额度提醒」独立于轮次读取。启用后由本机 Codex 使用已有登录定期联网查询。剩余不超过 15% 时提醒一次，降至 0% 可单独提醒。专注区下方只有一行，点开看余额和重置预估。无需此功能时关闭即可。

Codex 使用已安装的 Windows 应用提供的轮次状态接口。脚本通过零字节状态文件报信，支持待确认。两种来源都不代为执行任务、批准操作或请求模型。接入步骤、可用范围和 PowerShell 示例见 [试用指南](TRIAL.txt)。

在 [试用指南](TRIAL.txt) 查看启动、旧版数据迁移和清理方法。需要重建时，在本目录运行 [Build-Trial.ps1](Build-Trial.ps1)，选择一个新输出目录。[接续记录](STATUS.md) 列出了实测结果、未测条件和隔离桌面的复跑命令。

## 开发与复现

在新电脑上安装并登录 [Windows 桌面端](https://learn.chatgpt.com/docs/windows/windows-app)。选择原生 Windows 环境，用 PowerShell 在存放项目的目录执行下列命令。没有 Git 时先安装 [Git for Windows](https://git-scm.com/download/win)，再重新打开终端。

```powershell
git clone https://github.com/Sealdot/focus-garden.git
Set-Location focus-garden
git status --short --branch
```

要复现本次发行，请在新副本中检出标签，在 Windows 目录使用 .NET SDK 10.0.405 和 PowerShell 7。首次还原依赖需要联网，脚本要求输出目录为空或尚未创建。

```powershell
git switch --detach windows-v1.10.0
Set-Location Windows
dotnet --version
.\Build-Trial.ps1 -Output (Join-Path $PWD 'artifacts\trial-1.10.0')
```

要继续开发，请先读 [AGENTS.md](../AGENTS.md)、[当前进度](STATUS.md)和[平台差异](ALIGNMENT.md)。在独立分支修改 Windows 客户端。用隔离桌面和合成数据进行交互测试，复跑步骤见 [验收清单](ACCEPTANCE.md)。
