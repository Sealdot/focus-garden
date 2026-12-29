# 时景 · Windows 开发交接包

**从 Windows 11 上的一只栗子开始。** 用户在别的应用里打字，桌角的猫能被摸、能拖动，杯柄中间仍能点到后面的内容。用户只靠托盘爪印就能完成一次专注。

<p align="center">
  <img src="../docs/screenshots/companion/coffee.gif" width="340" alt="Mac 版参考动画，专注时杯碟亮起，咖啡逐渐减少"><br>
  <sub>Mac 版加速演示 · Windows 首轮先做桌宠和专注，冲泡动画留到下一轮。</sub>
</p>

[当前进度](STATUS.md) · [产品与交互](PRODUCT.md) · [技术与源码](PORTING.md) · [验收用例](ACCEPTANCE.md)

## Windows 1.9.0 本地试用

本地候选基于 [Windows 1.6.0](https://github.com/Sealdot/focus-garden/releases/tag/windows-v1.6.0)，对照 [Mac 3.15.0](https://github.com/Sealdot/focus-garden/releases/tag/v3.15.0)。完整解压到新的可写目录，双击 `FocusGarden.Windows.exe`。程序未签名。

在首页输入任务后选「只记下来」，或在底栏点「待办」。清单支持手动粘贴、单条预览、下一步、有效时长和重新打开。最近五轮专注可以「留到下次」，回首页再点「接着做」。选中待办只填入本轮，开始计时由你确认。默认只保存本地关联编号，可选标题也写入记录。

「更多 → 陪我等 AI」单独计时、写纸条、跟随已有轮次。核对项可主动存为待办。等待不计入专注。问题草稿仅供自己编辑复制，暂未接入模型。「看看 AI 前沿」需要另点「联网看一条」才读取 Hugging Face 的公开论文和技术博客。具体网络范围、留存及[差距](ALIGNMENT.md)请在使用前核对。

在「更多 → 照看电脑」中单独开启检查。新装默认关闭，升级沿用原选择。栗子会看整机处理器、物理内存和系统盘空间。持续繁忙时先减少动画，等你方便时再提醒。可以选择「这次恢复时提醒我」。关闭立即停止并清空读数及压力记录。此功能离线运行，不控制其他任务。判定条件和关闭方法见[试用指南](TRIAL.txt)。

「更多 → 设置 → 功能建议」默认关闭。开启后只根据已有状态推荐。可以稍后、按项关闭或恢复。查看建议只打开设置。所有功能合计 72 小时最多一次。

「照看电脑 → 安排重任务」默认关闭。主动接入的工具用 [PowerShell 模块](Tools/GardenGate.psm1)排队。卡片对照 [Mac 3.15.1 源码](https://github.com/Sealdot/focus-garden/blob/babeaf2ece06d4d8ee3b0437bb8036066176954b/docs/mac-work-gate.md)。核对范围后选择只排一次或当天同类，可随时预留 10 分钟、取消等待或撤回当天同类。原工具决定是否执行并回报实际进展。见[接入与空跑示例](WORK-GATE.md)。

左键爪印开始专注，右键爪印使用快捷操作，右键栗子直达桌面设置。任务提醒在「更多」里。所有来源默认关闭，不影响离线计时。

选择本机 Codex 或本机脚本后，普通成功只进入折叠的最近记录。需要等待某轮时，点「本轮设置」，选「完成时提醒」或写下验收项。待确认、失败和中断优先显示。切回「只提醒重要事项」会把未特别选择的普通成功移回记录。

失败或中断可在首页和列表点「知道了」，保留其他未读。待确认和带验收项的结果仍须进详情逐条处理，不代为批准。点气泡上的 × 或打开一条普通提醒，只把这一条标为已读。收起首页只清已展示的普通完成和额度轻提示。错过气泡、隐藏栗子或只看到了数量时，未读还在。

「Codex 额度提醒」独立于轮次读取。启用后由本机 Codex 使用已有登录定期联网查询。剩余不超过 15% 时提醒一次，降至 0% 可单独提醒。专注区下方只有一行，点开看余额和重置预估。无需此功能时关闭即可。

Codex 使用已安装的 Windows 应用提供的轮次状态接口。脚本通过零字节状态文件报信，支持待确认。两种来源都不代为执行任务、批准操作或请求模型。接入步骤、可用范围和 PowerShell 示例见 [试用指南](TRIAL.txt)。

在 [试用指南](TRIAL.txt) 查看启动、旧版数据迁移和清理方法。需要重建时，在本目录运行 [Build-Trial.ps1](Build-Trial.ps1)，选择一个新输出目录。[接续记录](STATUS.md) 列出了实测结果、未测条件和隔离桌面的复跑命令。

## 在 Windows 上交给 Codex

在新电脑上安装并登录 [Windows 桌面端](https://learn.chatgpt.com/docs/windows/windows-app)。选择原生 Windows 环境，用 PowerShell 在存放项目的目录执行下列命令。没有 Git 时先安装 [Git for Windows](https://git-scm.com/download/win)，再重新打开终端。

```powershell
git clone https://github.com/Sealdot/focus-garden.git
Set-Location focus-garden
git status --short --branch
```

已有副本就先检查当前分支和改动。在干净的 `main` 上可用 `git pull --ff-only` 更新。打开整个 **focus-garden** 文件夹，把下面这段交给 Codex。

> 继续开发时景 Windows 版。先读 AGENTS.md、Windows/README.md 和 Windows/STATUS.md，核对当前工作区。按交接包在独立分支接着做第一个未完成项，写代码、构建、跑测试并更新接续记录。若从零开始，完成 M1 的桌宠、托盘和离线专注，给我本地可试用包。优先后台工作，保留已有改动，不推送或发布。

如果只想先验证桌面行为，把任务收窄到 [W01–W04](ACCEPTANCE.md)。可用已有透明 PNG 验证窗口，再移植绘制逻辑。

## 首次开发前检查

在仓库根目录运行。已经具备相应工具的机器可以跳过安装。

```powershell
git --version
git branch --all
dotnet --list-sdks
dotnet new list wpf
```

- 建议首个目标为 Windows 11 x64、C#、.NET 10 SDK、WPF 及少量 Win32。先确认有 `10.0.x` SDK 和 `wpf` 模板。只装 Desktop Runtime 无法编译。使用 [微软安装指南](https://learn.microsoft.com/zh-cn/dotnet/core/install/windows) 或 `winget install --id Microsoft.DotNet.SDK.10 -e` 补齐 SDK，重开终端核对。无需先装 Xcode、WSL 或启动项目服务器。
- 干净的新副本在 `main` 上执行 `git switch -c windows/mvp`。如已有 Windows 分支，先检查其提交和 [接续记录](STATUS.md)，优先继续原分支。切勿重置用户改动。不要把 `v3.9.0` 检出为开发分支，该标签早于这份交接包。
- [技术说明](PORTING.md) 给出了空目录建项、测试和打包命令。首次还原 NuGet 依赖可能需要联网。应用的核心计时流程应能离线完成。

## 交接范围

这份材料以 [Mac 3.9.0（22）](../docs/releases/v3.9.0.md) 和 [iPhone 3.2.0 源码](../project.yml) 为参照，提炼了产品方案 1.2 中适用于 Windows 的设计。交接起点只有设计、测试样例和已有 Apple 代码。Windows 构建与真机验证状态以 [接续记录](STATUS.md) 为准。

| 顺序 | 交给用户试什么 | 何时进入下一步 |
| --- | --- | --- |
| M1 · 桌角专注 | 看见栗子，摸猫或拖动，从托盘计时，收起和恢复，离线保存 | 打字不丢焦点，透明区可点穿，暂停、提前结束和重启不多记时间。本机能解压试用 |
| M2 · 把工作接回来 | 咖啡与爪印、手动等待、写下检查项、看结果、留下一步 | 拒绝所有 AI 权限也能完成两轮，隐藏桌宠仍可从托盘找回 |
| M3 · 可选的系统集成 | 逐项验证来源、提醒、问答、多屏跟随和环境感知 | 每项都能说明是否可用、读取什么、如何关闭。缺少证据时保留手动入口 |

开发工具的登录只供本次开发使用。运行中的时景无须读取开发者的账号、本机任务或历史对话。
