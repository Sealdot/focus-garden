[下载 Windows 11 x64](https://github.com/Sealdot/focus-garden/releases/download/windows-v1.12.0/FocusGarden-Windows-1.12.0-win-x64.zip) · [SHA-256](https://github.com/Sealdot/focus-garden/releases/download/windows-v1.12.0/SHA256SUMS.txt) · [使用指南](https://github.com/Sealdot/focus-garden/blob/windows-v1.12.0/Windows/README.md) · [上一版 1.10.0](https://github.com/Sealdot/focus-garden/releases/tag/windows-v1.10.0)

### 先读原文，想聊时再问

收到 AI 前沿推荐时，点标题或「读原文」，默认浏览器会打开来源网站。想过一会儿再看，可以从爪印回到同一篇。近期推荐在本次运行期间保留最近 14 天内的最多 8 篇文章，随时可以清空。

点「问 AI」会先打开编辑区。可以自己写问题，也可以选一句示例。发送前能看清标题、来源、日期和节选，并修改或复制正文。时景不会自动抓取文章全文。浏览列表和打开原文不使用模型额度，确认发送后才通过本机 Codex 尝试提问。

### 从 1.10.0 升级还能得到什么

- **私人话题和项目提醒**　在「陪我等 AI → 聊点自己的」添加兴趣或项目别名。给项目留一句提醒，关联待办，下次选中它时就能看到。资料以明文保存在本机 **Data/topics.json**，主动邀请默认关闭。
- **开会时安静**　在「更多 → 会议免扰」手动选 30 分钟、1 小时或 2 小时，随时可以提前结束。气泡收起，未读、计时和重任务队列保留。时景不读取日历或麦克风。
- **照看电脑**　电脑持续忙碌时，可以先查看、编辑现象摘要，再决定是否向 Codex 提问。暂停气泡期间继续检查和排队，首页分开显示等待放行和等待电脑恢复。
- **待处理事项**　关闭来源后，待确认和需要核对的结果仍保留。陪等时可以看到是否已设提醒。从清单选待办时可以核对可选与跳过的数量。

<p align="center">
  <img src="https://raw.githubusercontent.com/Sealdot/focus-garden/windows-v1.12.0/docs/screenshots/paw/windows-project.png" width="292" alt="在项目中保存一条检查离线模式的提醒，并关联待办">
  <img src="https://raw.githubusercontent.com/Sealdot/focus-garden/windows-v1.12.0/docs/screenshots/paw/windows-meeting.png" width="292" alt="会议免扰，已选一小时，可提前结束">
</p>

### 安装与升级

1. 退出旧版，备份原目录中的 **Data**，保留旧程序以便回退。
2. 按上方 SHA-256 校验下载，将 ZIP 完整解压到新的可写目录。首次使用可直接启动。
3. 升级时先把 **Data** 副本放在新程序旁，再运行 **FocusGarden.Windows.exe**。在通知区域点击爪印。

程序自带 .NET 运行时，未签名。使用可选的[重任务协调](https://github.com/Sealdot/focus-garden/blob/windows-v1.12.0/Windows/WORK-GATE.md)时，请用同一普通 Windows 用户运行时景和接入工具。

### 测试范围

原机 226 项单元测试通过，29 组桌面与协议检查共 694 条通过记录，包含桌面隔离检查。已验证从 1.10.0 和 1.11.0 直接升级。[GitHub Windows 构建](https://github.com/Sealdot/focus-garden/actions/runs/52470652755)重新运行了单测、桌面交互、解压启动和从公开版 1.10.0 升级的测试。下载包中 272 个文件的相对路径和内容与原机验收包逐一匹配。

[另一次 Windows 复测](https://github.com/Sealdot/focus-garden/actions/runs/52471562415)使用发行包里的程序库，从公开列表取回一条近期推荐，复制问题和地址后从系统剪贴板回读成功，并用固定公开链接启动了浏览器。尚未验证最终页面、真实订阅问答和个人任务。部分不符合地址规则的文章可能不会显示。多屏、锁屏和休眠恢复仍待真机确认。

[验收记录](https://github.com/Sealdot/focus-garden/blob/windows-v1.12.0/Windows/STATUS.md) · [跨平台差异](https://github.com/Sealdot/focus-garden/blob/windows-v1.12.0/Windows/ALIGNMENT.md) · [Mac 版](https://github.com/Sealdot/focus-garden/releases/tag/v3.15.0)

### Focus Garden for Windows 1.12.0

Open the original article in your browser, return to a recent recommendation, or draft a question and review exactly what goes to Codex before sending it. You can also set a meeting timer for quiet time and edit a summary of PC conditions before asking for help.

The unsigned ZIP includes the .NET runtime. Quit the old app and back up **Data**. Extract into a new writable folder, copy **Data** next to **FocusGarden.Windows.exe**, then run it. A separate hosted check verified live feed retrieval, clipboard round-trips and browser launch. A signed-in subscription and the final browser page were outside the test run.
