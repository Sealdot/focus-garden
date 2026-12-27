## 时景 Windows 1.6.0 · 同一条提醒，只看一次

[下载 Windows 11 x64 试用版](https://github.com/Sealdot/focus-garden/releases/download/windows-v1.6.0/FocusGarden-Windows-1.6.0-win-x64.zip) · [SHA-256](https://github.com/Sealdot/focus-garden/releases/download/windows-v1.6.0/SHA256SUMS.txt) · [试用指南](https://github.com/Sealdot/focus-garden/blob/windows-v1.6.0/Windows/TRIAL.txt)

栗子提醒你 Codex 额度还剩 2% 时，点一下气泡上的 **×**，托盘就不再提示同一条。降到 1% 时保持安静，用尽时再提醒一次。

- **错过气泡**　气泡自己消失时保留未读。低额度和重置提示只在专注区下方占一行，点开可看详情。
- **看完收起**　收起首页时，只清除已展示的普通完成和额度轻提示。其他未读仍保留。普通结果可在「最近记录」里回看。
- **留给你决定**　待确认和留有验收项的任务会保留。批准或拒绝仍回原工具操作。

<img src="https://raw.githubusercontent.com/Sealdot/focus-garden/windows-v1.6.0/docs/screenshots/paw/windows-quota.png" width="340" alt="模拟 Codex 额度还剩 2%，Windows 托盘小卡的专注区下方只留一行">

### 开启额度提醒

从 **爪印 → 更多 → 任务提醒 → 选择来源** 勾选 **Codex 额度提醒**。新装和升级均默认关闭，也可以只开额度提醒。开启后，本机已登录的 Microsoft Store 版 Codex 约每 5 分钟联网查询一次，不调用模型。剩余 15% 或更低时开始提醒。

Windows 暂不支持 Devin 额度。时景不会读取账号身份，切换 Codex 账号前请先关闭额度提醒，换好后再开启。

### 安装与升级

使用 Windows 11 x64。升级前退出旧版并备份 **Data**。将 ZIP 完整解压到可写的新目录，把旧版 **Data** 复制到新程序旁，再运行 **FocusGarden.Windows.exe**。程序自带 .NET 运行时，未签名。

已用 0.1.1、1.4.0 和 1.5.0 的模拟资料验证升级。1.5.0 的暂停状态、手记、语言和原有提醒偏好均能保留。额度提醒使用模拟响应验证，未使用个人账号或真实聊天。

原机和 [GitHub Windows 构建](https://github.com/Sealdot/focus-garden/actions/runs/52086215003) 均通过 96 项单元测试。下载包的 270 个文件与原机验收包逐一相同。请用发布页的 **SHA256SUMS.txt** 校验下载的 ZIP。

[Windows 验收与已知限制](https://github.com/Sealdot/focus-garden/blob/windows-v1.6.0/Windows/STATUS.md) · [Mac 3.14.1](https://github.com/Sealdot/focus-garden/releases/tag/v3.14.1)

## Focus Garden for Windows 1.6.0 · Dismiss an alert once

Close a Codex allowance bubble to clear the same notice in the tray. If it times out, the notice stays unread. Low and reset notices take one line below the focus controls. A drop from 2% to 1% stays quiet. Running out triggers a separate alert. Approval requests and tasks with review notes stay available.

Allowance alerts are off by default and use the local Codex app. Windows 11 x64 preview, unsigned. Quit the previous version, back up **Data**, extract the entire ZIP to a new writable folder and copy **Data** beside **FocusGarden.Windows.exe** before launching.
