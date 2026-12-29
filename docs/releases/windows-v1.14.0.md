[下载 Windows 11 x64 ZIP](https://github.com/Sealdot/focus-garden/releases/download/windows-v1.14.0/FocusGarden-Windows-1.14.0-win-x64.zip) · [SHA-256](https://github.com/Sealdot/focus-garden/releases/download/windows-v1.14.0/SHA256SUMS.txt) · [使用指南](https://github.com/Sealdot/focus-garden/blob/windows-v1.14.0/Windows/README.md) · [上一公开版 1.12.0](https://github.com/Sealdot/focus-garden/releases/tag/windows-v1.12.0)

### 从爪印找回那天做的事

点托盘爪印，进入 **更多 → 记录与工作室 → 爪印日历**。月历里能跳到上一次有记录的日子，周图里点一天就能看当时的专注记录、手记和进展。空闲时点栗子的杯子，也能看到今天的累计时长和爪印。

<p align="center">
  <img src="https://raw.githubusercontent.com/Sealdot/focus-garden/windows-v1.14.0/docs/screenshots/paw/windows-month.png" width="318" alt="Windows 爪印月历，选择日期查看当天的专注记录">
  <img src="https://raw.githubusercontent.com/Sealdot/focus-garden/windows-v1.14.0/docs/screenshots/paw/windows-week.png" width="318" alt="Windows 周图，按天回看专注时间和整印">
</p>

一天里多次专注可以累加。上午 19 分 58 秒，下午 7 分 03 秒，当天就是 27 分 01 秒，获得一枚整印。5 分钟起显示浅印，每满 25 分钟增加一枚整印。周、月统计把每天的整印相加。暂停和休息不计时，跨午夜的专注按当地日期拆分。

### 从 1.12.0 升级

- **专注和休息**　除了倒计时，还可以选「正计时」，从零开始，做完点「保存记录」。休息有独立计时器，结束后由你决定何时开工。
- **默认时长**　在「改时长」里可以只改下一轮，也可以保存为个人默认。选中已关联项目的待办后，还能单独设项目默认。本轮设置优先，其次是项目，再是个人。
- **补写标题与记录结果**　专注中可填一次空标题，原待办名称保持不变。结束后可为这一轮选「完成了」「有进展」或「被打断」，整件待办由你另行勾选。
- **提醒和电脑照看**　待确认事项可以稍后处理，徽标会保留。清理已读记录需要单独确认。停用电脑照看前可以先查看对排队任务的影响。

### 安装与验证

程序自带 .NET 运行时，未签名。请用上方 SHA-256 文件校验下载，将 ZIP 完整解压到新的可写目录，运行 **FocusGarden.Windows.exe**。首次启动后在通知区域找爪印。

**升级前**先退出旧版并备份 **Data**。把它的副本放在新程序旁再启动，保留旧目录以便回退。

原机通过 257 项单元测试和 29 组共 748 条检查，其中包含 29 条桌面隔离检查。已分别验证从 1.12.0、1.13.0 直接升级。[GitHub Windows 构建](https://github.com/Sealdot/focus-garden/actions/runs/52483194945)通过 257 项单测及 25 组共 668 条检查，包含 25 条桌面隔离检查。用公开版 1.12.0 创建记录再升级，保留了暂停状态、记录秒数、待办关联和提醒偏好。公开 ZIP 中 272 个文件的路径和内容与原机验收包逐一匹配。

本次使用隔离桌面和合成数据。真实账号与订阅问答、多屏缩放、锁屏和实际休眠恢复仍待实机验证。

[验收记录](https://github.com/Sealdot/focus-garden/blob/windows-v1.14.0/Windows/STATUS.md) · [跨平台差异](https://github.com/Sealdot/focus-garden/blob/windows-v1.14.0/Windows/ALIGNMENT.md) · [Mac 版](https://github.com/Sealdot/focus-garden/releases/tag/v3.15.0)

### Focus Garden for Windows 1.14.0

Open **More → Records & studio** to revisit a day in the paw calendar. Select a day in the weekly chart to see the original sessions and notes. Every 25 minutes of saved focus earns a paw print for that day. Breaks and pauses are excluded.

Count up from zero, take a timed break or set a focus length for a single session, a linked project or your personal default. Add a missing title while the timer runs and record progress without closing the entire to-do.

The unsigned x64 ZIP includes the .NET runtime. To upgrade, quit the old app, back up **Data**, extract the ZIP into a new writable folder, then copy **Data** beside **FocusGarden.Windows.exe** before starting.
