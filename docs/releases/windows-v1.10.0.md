[下载 Windows 11 x64 试用版](https://github.com/Sealdot/focus-garden/releases/download/windows-v1.10.0/FocusGarden-Windows-1.10.0-win-x64.zip) · [SHA-256 校验值](https://github.com/Sealdot/focus-garden/releases/download/windows-v1.10.0/SHA256SUMS.txt) · [试用指南](https://github.com/Sealdot/focus-garden/blob/windows-v1.10.0/Windows/TRIAL.txt)

在托盘点 **爪印 → 更多 → 陪我等 AI**。等任务时可以留一张纸条，或点 **看看 AI 前沿** 读最近的论文和技术博客。点「让 Codex 讲讲」并确认发送后，就可以在小卡里读回答。收起小卡，再点 **继续阅读** 能回到刚才那一段，没写完的追问也还在。

<p align="center">
  <img src="https://raw.githubusercontent.com/Sealdot/focus-garden/windows-v1.10.0/docs/screenshots/paw/windows-wait.png" width="292" alt="陪我等 AI，写下核对项后可加入待办、提问或浏览公开资料">
  <img src="https://raw.githubusercontent.com/Sealdot/focus-garden/windows-v1.10.0/docs/screenshots/paw/windows-todos.png" width="292" alt="我的待办，下一步和两轮专注的累计时长">
</p>

### 从 Windows 1.6.0 升级后

- **接着做一件事**　把待办先记下来，下一轮接着做。每件事分别累计有效专注时间，陪等时间单独计算。验收项可以转成待办。
- **让栗子少打扰你**　可暂停气泡 30 分钟。点一条失败或中断消息的「知道了」，其他消息和待核对事项会保留。功能建议可以单独关闭。
- **照看电脑**　开启后检查处理器、物理内存和系统盘空间。持续忙碌时减少动画。可以另开[本机重任务协调](https://github.com/Sealdot/focus-garden/blob/windows-v1.10.0/Windows/WORK-GATE.md)，把电脑留给自己 10 分钟，或只放行这一次。仅处理通过 PowerShell 接口主动接入的请求，实际启动仍由原工具负责。
- **聊一句**　可选择只看一次公开资料，或关注后在等待时收到邀请。浏览列表不调用模型。提问前可以查看和编辑要发送的内容，确认后会使用本机 Microsoft Store 版 Codex 已登录的 ChatGPT 订阅额度。无法核实账号或额度时保留草稿。清空聊天或退出会丢弃对话。

### 使用重任务协调

用同一普通 Windows 用户启动时景和接入的工具。若提示管道所有者不匹配，请回到原工具核对状态，避免重复提交。随包 WORK-GATE.md 中的目录仅为示例，请改成实际解压目录。

### 安装与验证

退出旧版，先备份 **Data**。将 ZIP 完整解压到新的可写目录，把旧版 **Data** 复制到新程序旁，运行 **FocusGarden.Windows.exe**。程序自带 .NET 运行时，未签名。请用上方 SHA-256 文件校验下载包。

原机通过 171 项单元测试和 26 组桌面与协议检查。已用隔离资料验证从 1.6、1.7、1.8、1.9 直接升级。[GitHub Windows 构建](https://github.com/Sealdot/focus-garden/actions/runs/52458482647)的 272 个文件与原机验收包逐一匹配。

**验证范围**　问答已验证本机空白会话隔离，账号、额度和回答使用测试替身。新闻使用离线样本。真实订阅问答、在线新闻、生产任务接入、锁屏和实体多屏操作尚未实测。

[验收记录](https://github.com/Sealdot/focus-garden/blob/windows-v1.10.0/Windows/STATUS.md) · [跨平台差异](https://github.com/Sealdot/focus-garden/blob/windows-v1.10.0/Windows/ALIGNMENT.md) · [Mac 3.15.0](https://github.com/Sealdot/focus-garden/releases/tag/v3.15.0)

### Focus Garden for Windows 1.10.0

Resume a to-do across focus sessions, keep a separate timer while you wait for AI, and return to your reading position and draft. Browse recent AI articles on demand or opt in to quiet invitations. Review each question before sending it through your local Codex subscription. PC monitoring and scheduling for explicitly connected tools are separate options.

Unsigned Windows 11 x64 preview. Quit the previous version, back up **Data**, extract the entire ZIP into a new writable folder, then copy **Data** next to **FocusGarden.Windows.exe**. Tests used isolated data and offline responses. Live subscription requests and news feeds remain unverified. For optional scheduling, run both apps as the same standard Windows user.
