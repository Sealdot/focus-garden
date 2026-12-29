# Windows 功能对照 · 2026-12-29

本地 Windows 1.8.0 在 1.7.0 上增加推荐与本机重任务协调。公开版对照 [Windows 1.6.0](https://github.com/Sealdot/focus-garden/releases/tag/windows-v1.6.0) 和 [Mac 3.15.0](https://github.com/Sealdot/focus-garden/releases/tag/v3.15.0)。[主线 babeaf2](https://github.com/Sealdot/focus-garden/commit/babeaf2ece06d4d8ee3b0437bb8036066176954b) 的 3.15.1 放行体验按源码核对。Windows 保持独立版本。验收范围见 [STATUS](STATUS.md)。

## 照看与放行

对照 [Mac 说明](https://github.com/Sealdot/focus-garden/blob/babeaf2ece06d4d8ee3b0437bb8036066176954b/docs/mac-work-gate.md)、FeatureTips.swift、ComputerCare.swift、CareCoordination.swift 和 garden_run.py。

| 项目 | 本机可用 | 平台差异、缺口和验证边界 |
| --- | --- | --- |
| 功能建议 | 独立默认关，3 分钟后每分钟判断，空闲 8 至 120 秒，三种已实现功能，72 小时全局冷却，稍后 7 天，未处理 21 天，按项关闭和恢复 | 依 Windows 通知状态和输入空闲判断。专注、浮卡、隐藏、穿透、未读、待协调或压力下避让。未接入音频或日历会议。时钟和压力边界用注入测试 |
| 资源与恢复 | 原生 CPU、物理内存、系统卷、动画节流、一次性恢复提醒 | 用物理内存占比替代 Mac 压力级别，无热状态、换出速率、历史列表或模型解释。自然持续高压和实际睡眠未验 |
| 等候 | 同一可携目录和用户的本地管道，只接受元数据。原工具轮询，卡片说明项目、工具、动作、配置、开销、压力及到期时间 | 显式 PowerShell 接口，来源标签自报。未接管其他命令。不配置 Xcode、模拟器、助手钩子、跨工程编译锁或降并发参数。不跨安装统一排队 |
| 确认 | 一次或今日同类均二次确认，日授权严格匹配六字段，可撤回。本地午夜、关闭、退出清除，失联清对应范围。可预留 10 分钟或取消单个等待 | 仅安排时段。既有执行授权、人员审阅、工程锁及进程管理都由原工具负责。原工具实际生产接入未验 |
| 回执 | 候选、复核、最长 7 秒交接、启动回报、心跳、完成或失败。失联不重发。交接后失联需要核实，退出不保留队列 | 使用真实管道与模块，隔离桌面下的虚构项目与内存操作。没有运行真实项目。未做跨账户、跨主机渗透测试 |

## 其他体验

对照 [AI 陪等](https://github.com/Sealdot/focus-garden/blob/babeaf2ece06d4d8ee3b0437bb8036066176954b/docs/mac-ai-wait.md)、[待办](https://github.com/Sealdot/focus-garden/blob/babeaf2ece06d4d8ee3b0437bb8036066176954b/docs/mac-todos.md)、GardenTodos.swift、WaitingGuide.swift 和 FrontierNews.swift。

| 项目 | Windows 1.8.0 已实现 | 待补或未验证 |
| --- | --- | --- |
| 待办与续做 | 专注轮次、手记、有效时间、最近记录 | 独立待办、留到下次、跨轮关联、核对项入清单、项目和清单导入 |
| 陪等、聊天 | 按轮选择完成提醒或验收项，任务状态与计时分离 | 离线陪等计时与纸条、等待绑定、聊天草稿、连续追问、订阅回答和主动搭话 |
| AI 前沿 | 无公开内容请求 | 近两周论文与博客、单次查看、订阅与去重、等待期间邀请、解释原理 |
| 任务来源 | 本机商店版 Codex 状态接口，Windows 零字节脚本信号 | 脚本可显式上报待确认。无通用权限钩子、Devin Local 自动发现、回原对话或登录启动。Codex 只验空白资料和合成轮次 |
| 消息 | 默认静默成功，按轮与每轮选项、未读、失败和中断逐条知道了。待确认和验收保护 | 没有自动批准、重试或撤销外部操作。需专用环境验证真实通知免打扰、键鼠和多屏 |
| 额度 | Codex 剩余、阈值、用尽与周期变化独立开关 | 仅验隔离回应，未登录查真实额度。尚无 Devin 日周额度或账号切换连续性证明 |
| 桌面与工作室 | Windows 托盘、WPF 桌宠、穿透、位置与大小、专注和本地持久化 | Mac 菜单栏、Spaces、Apple 设备接续与平台接口不照搬。音量保护、会议感知、天气、成长、工作室、附件、完整统计和跨设备同步另行评估 |
