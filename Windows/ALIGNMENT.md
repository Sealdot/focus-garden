# Windows 功能对照 · 2026-12-29

本地 Windows 1.8.0 在 1.7.0 上增加推荐与本机重任务协调。公开版对照 [Windows 1.6.0](https://github.com/Sealdot/focus-garden/releases/tag/windows-v1.6.0) 和 [Mac 3.15.0](https://github.com/Sealdot/focus-garden/releases/tag/v3.15.0)。[主线 babeaf2](https://github.com/Sealdot/focus-garden/commit/babeaf2ece06d4d8ee3b0437bb8036066176954b) 的 3.15.1 放行体验按源码核对。Windows 保持独立版本。验收范围见 [STATUS](STATUS.md)。

后续增量 1.9.0 继续使用上述协调协议，在同一资料库内增加待办、陪等、按需阅读和提醒控制。

1.10.0 在 [Mac 等待页](https://github.com/Sealdot/focus-garden/blob/babeaf2ece06d4d8ee3b0437bb8036066176954b/docs/mac-ai-wait.md) 的基础上补充阅读位置、追问、可编辑发送预览和前沿关注。按 [Codex App Server](https://developers.openai.com/codex/app-server/) 与本机实际协议回执检查。版本号独立，功能和证据分列。

## 照看与放行

对照 [Mac 说明](https://github.com/Sealdot/focus-garden/blob/babeaf2ece06d4d8ee3b0437bb8036066176954b/docs/mac-work-gate.md)、FeatureTips.swift、ComputerCare.swift、CareCoordination.swift 和 garden_run.py。

| 项目 | 本机可用 | 平台差异、缺口和验证边界 |
| --- | --- | --- |
| 功能建议 | 独立默认关，3 分钟后每分钟判断，空闲 8 至 120 秒，三种已实现功能，72 小时全局冷却，稍后 7 天，未处理 21 天，按项关闭和恢复 | 依 Windows 通知状态和输入空闲判断。专注、浮卡、隐藏、穿透、未读、待协调或压力下避让。未接入音频或日历会议。时钟和压力边界用注入测试 |
| 资源与恢复 | 原生 CPU、物理内存、系统卷、动画节流、一次性恢复提醒。1.9 增加离线说明和 24 小时内最近 20 条内存事件，显示前三条，可清空 | 用物理内存占比替代 Mac 压力级别，无热状态、换出速率或模型解释。自然持续高压和实际睡眠未验 |
| 等候 | 同一可携目录和用户的本地管道，只接受元数据。原工具轮询，卡片说明项目、工具、动作、配置、开销、压力及到期时间 | 显式 PowerShell 接口，来源标签自报。未接管其他命令。不配置 Xcode、模拟器、助手钩子、跨工程编译锁或降并发参数。不跨安装统一排队 |
| 确认 | 一次或今日同类均二次确认，日授权严格匹配六字段，可撤回。本地午夜、关闭、退出清除，失联清对应范围。可预留 10 分钟或取消单个等待 | 仅安排时段。既有执行授权、人员审阅、工程锁及进程管理都由原工具负责。原工具实际生产接入未验 |
| 回执 | 候选、复核、最长 7 秒交接、启动回报、心跳、完成或失败。失联不重发。交接后失联需要核实，退出不保留队列 | 使用真实管道与模块，隔离桌面下的虚构项目与内存操作。没有运行真实项目。未做跨账户、跨主机渗透测试 |

## 其他体验

对照 [AI 陪等](https://github.com/Sealdot/focus-garden/blob/babeaf2ece06d4d8ee3b0437bb8036066176954b/docs/mac-ai-wait.md)、[待办](https://github.com/Sealdot/focus-garden/blob/babeaf2ece06d4d8ee3b0437bb8036066176954b/docs/mac-todos.md)、GardenTodos.swift、WaitingGuide.swift 和 FrontierNews.swift。

| 项目 | Windows 1.10.0 范围 | 待补或未验证 |
| --- | --- | --- |
| 待办与续做 | 只记一件、手动清单预览、标题入历史可选、最近五轮留到下次、跨轮统计、下一步、改名、完成和重开。纸条或结果按来源编号防重 | 单一清单，无多项目分配、删除、工作室旧记录浏览或同步 |
| 陪等 | 独立本机计时和纸条、与专注并行，可从首五个已关注轮次选择一个跟随，开启完成提醒，核对项主动转存 | 结束不取消原工具工作或提醒。未处理跨进程或跨设备延续 |
| 等待聊天 | 首页回到阅读位置，保留输入和预览编辑，清空及换题。内存四轮、至多两轮节选。每次预览后手动确认。订阅和普通额度双检、独立临时空工具会话、只接受匹配轮次的最终回答 | 依赖商店版 Codex 的实验接口。空白环境仅实测会话建立，订阅、额度、连续追问、账号切换和故障用协议替身。未用真实登录或模型。无私人兴趣、项目记忆、标题授权和照看页摘要问答 |
| AI 前沿 | 单次或独立关注，Hugging Face 论文与博客、NVIDIA 中国开发者博客。UTC 日期、14 天、4 小时内存缓存、失败退避、最近 80 条摘要、讲解和追问。手动或已连接的进行中轮次共用邀请条件 | 固定列表仅用离线响应验收。线上可达性、格式变化和内容质量未验。提供可选中原文地址，无自动打开页面。无项目或兴趣邀请 |
| 静默 | 等满 5 分钟，空闲 30 至 150 秒，重叠批次一次，间隔至少 30 分钟。今天安静可撤回。Windows [输入桌面](https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-getuserobjectinformationw)和[通知状态](https://learn.microsoft.com/en-us/windows/win32/api/shellapi/ne-shellapi-query_user_notification_state)替代 Mac 的锁屏、通知条件 | 真实锁屏、会议、显示器休眠与系统免打扰未做真机验证。未接入会议识别，不保证检测到所有通话 |
| 任务来源 | 本机商店版 Codex 状态接口，Windows 零字节脚本信号。检查连接仅复查已开启的来源和失败的额度查询 | 脚本可显式上报待确认。无通用权限钩子、Devin Local 自动发现、回原对话或登录启动。Codex 只验空白资料和合成轮次 |
| 消息 | 默认静默成功，按轮与每轮选项、未读、失败和中断逐条知道了。待确认和验收保护，支持暂停气泡 30 分钟 | 没有自动批准、重试或撤销外部操作。需专用环境验证真实通知免打扰、键鼠和多屏 |
| 额度 | Codex 剩余、阈值、用尽与周期变化独立开关 | 仅验隔离回应，未登录查真实额度。尚无 Devin 日周额度或账号切换连续性证明 |
| 桌面与工作室 | Windows 托盘、WPF 桌宠、穿透、位置与大小、专注和本地持久化 | Mac 菜单栏、Spaces、Apple 设备接续与平台接口不照搬。音量保护、会议感知、天气、成长、工作室、附件、完整统计和跨设备同步另行评估 |
