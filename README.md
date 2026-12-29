<p align="center">
  <img src="docs/art/mac-icon.png" width="84" alt="Chestnut, an orange tabby asleep against green hills">
</p>

<h1 align="center">Focus Garden · 时景</h1>

<p align="center">
  <strong>A pixel cat that remembers where&nbsp;you&nbsp;left&nbsp;off.</strong><br>
  Focus offline. Let Chestnut watch an AI task. Return to the next step you saved.<br>
  <strong>栗子陪你专注，替你等 AI。点「接着做」，找回上次的任务和下一步。</strong>
</p>

<p align="center">
  <strong>Download 下载</strong> · <strong><a href="https://github.com/Sealdot/focus-garden/releases/download/v3.15.0/FocusGarden-3.15.0-Mac.zip">Mac</a></strong>
  ·
  <strong><a href="https://github.com/Sealdot/focus-garden/releases/download/windows-v1.14.0/FocusGarden-Windows-1.14.0-win-x64.zip">Windows 11 preview</a></strong><br>
  <a href="#install-on-mac">Mac 安装</a> · <a href="#install-on-windows">Windows 安装</a> · <a href="#build-locally">Build from source</a>
</p>

<p align="center">
  <a href="https://github.com/Sealdot/focus-garden/raw/refs/heads/main/docs/art/focus-garden-day.mp4">
    <picture>
      <source media="(prefers-reduced-motion: reduce)" srcset="docs/art/focus-garden-day.png">
      <img src="docs/art/focus-garden-day.gif" width="864" alt="A writer starts a 25-minute newsletter session. Chestnut signals when AI finishes resizing photos. Later, Continue brings back the note to add captions.">
    </picture>
  </a><br>
  <sub><strong>A day with Chestnut</strong> · <a href="https://github.com/Sealdot/focus-garden/raw/refs/heads/main/docs/art/focus-garden-day.mp4">20-second video (MP4)</a><br>Illustrated demo · Fictional tasks · 模拟数据</sub>
</p>

## Try it · 跟着栗子试一轮

**1. Make time to write.** Open the paw in the Mac menu bar or Windows tray. Enter “Garden newsletter” and start a 25-minute session. Close the menu and keep writing. The four marks on the saucer light up as you go.

点菜单栏或任务栏里的爪印，输入「写园艺通讯」，开始专注 25 分钟。收起小卡继续写，扫一眼杯碟上的四格就知道进度。

**2. Keep writing while AI works.** While Codex resizes the photos, enable task alerts and choose **Notify when done** for that task. Chestnut lets you know when the photos are ready. Other routine completions stay quiet by default.

假如 Codex 正在调整配图尺寸，开启任务提醒，给这一轮选「完成时提醒」。栗子会在图片处理好时叫你，其他普通完成默认只留记录。[Mac 设置](docs/mac-ai-wait.md#开启任务提醒) · [Windows 设置](Windows/TRIAL.txt)

**3. Leave yourself a next step.** After the session, open its record, choose **Keep for later** and write “Add photo captions.” Tonight, **Continue** brings back the newsletter and that note. You decide when to start the next timer.

收工后打开这轮记录，点「留到下次」，记一句「给照片加图注」。晚上点「接着做」，任务和下一步一起回来，准备好再开始计时。

**Work offline.** The timer, to-dos and notes work without an account. AI alerts are optional. A separate wait timer keeps AI waiting time out of your focus total.

专注、待办和手记都能离线用，无需账号。等 AI 也可以单独计时，等待时长不会算进专注。

## Get started · 下载与安装

Both apps support English and Simplified Chinese. 两端均支持简体中文和英文。

### Install on Mac

**Mac 3.15.0 · macOS 14+ · Apple silicon and Intel** · [Mac guide 使用指南](docs/focus-companion.md) · [Release notes 更新说明](https://github.com/Sealdot/focus-garden/releases/tag/v3.15.0) · [SHA-256](https://github.com/Sealdot/focus-garden/releases/download/v3.15.0/SHA256SUMS.txt)

Quit the previous version, unzip the [Mac download](https://github.com/Sealdot/focus-garden/releases/download/v3.15.0/FocusGarden-3.15.0-Mac.zip) and move **FocusGarden.app** to **Applications**. Launch it and look for the paw in the menu bar. The app has no Dock icon. This build is locally signed without Apple notarization. If macOS blocks it, you can [build from source](#build-locally).

更新前先备份资料并退出旧版。解压后把 **FocusGarden.app** 拖到「应用程序」，打开后点菜单栏爪印。下载版为本地签名，未经 Apple 公证，可能被系统拦截。

### Install on Windows

**Windows 1.14.0 preview · Windows 11 x64** · [Windows guide 使用指南](Windows/README.md) · [Release notes 更新说明](https://github.com/Sealdot/focus-garden/releases/tag/windows-v1.14.0) · [SHA-256](https://github.com/Sealdot/focus-garden/releases/download/windows-v1.14.0/SHA256SUMS.txt)

Extract the entire [Windows ZIP](https://github.com/Sealdot/focus-garden/releases/download/windows-v1.14.0/FocusGarden-Windows-1.14.0-win-x64.zip) into a new writable folder. Run **FocusGarden.Windows.exe** and look for the paw in the system tray. This preview is unsigned. When upgrading, quit the old app, back up **Data** and copy it beside the new executable before starting.

完整解压到新的可写目录，运行 **FocusGarden.Windows.exe**，在通知区域找爪印。试用版未签名。升级时先退出旧版、备份 **Data**，把它复制到新程序旁再启动。

[Windows 1.14.0 verification notes · 实测范围](Windows/STATUS.md) cover the paw calendar, session history, clean starts and upgrades. [GitHub Windows 测试](https://github.com/Sealdot/focus-garden/actions/runs/52483194945)验证了爪印日历、记录回看、解压启动和从 1.12.0 升级。真实订阅问答尚未实测。

## Everyday uses · 更多日常场景

| When you’re… | Try this | 从这里开始 |
| --- | --- | --- |
| Writing between meetings | Capture a new to-do without stopping the timer. See the time spent on one task across sessions. | [顺手记待办，回来接着写](docs/mac-todos.md) |
| Waiting on a long run | Set a separate wait timer or write down what to check when the result arrives. | [Mac 陪等与核对](docs/mac-ai-wait.md) · [Windows 陪等](Windows/README.md) |
| Taking a short break | Read a recent AI paper or engineering post. Choose whether to ask Codex a question. | [看看 AI 前沿](docs/mac-ai-wait.md#聊一句) |
| Listening or on a call | On Mac, Chestnut puts on headphones for music and slips away during calls. Your timer keeps running. | [听歌与开会](docs/focus-companion.md#环境感知) |
| Running a heavy build | Optionally let connected tools wait until the computer is less busy. | [Mac 安排重任务](docs/mac-work-gate.md) · [Windows 安排重任务](Windows/WORK-GATE.md) |

**Choose which tools to follow.** Mac supports Codex and Devin Local. Windows supports local Codex and scripts. You can also leave task alerts off and use the wait timer on its own.

Mac 可以关注 Codex 和 Devin Local，Windows 可以关注本机 Codex 和脚本。待确认提醒需单独设置，栗子不会替你批准操作。

## Guides · 界面与操作指南

<details>
<summary>Start a timer and resume a to-do · 从爪印开始，跨多轮接着做</summary>

## Start from the paw · 点爪印就能开始

点 Mac 菜单栏或 Windows 任务栏通知区域的爪印。任务可以留空，点 **开始专注 25 分钟** 即可计时。点 **改时长** 可临时调整本轮时长。Windows 也可以保存个人或项目默认时长。计时中可以暂停、继续或提前结束。收起小卡和隐藏栗子都不会停表。点底栏 **待办** 看清单，点 **更多** 找外观和设置。在 Mac 上，点栗子名字下方的时长可以看今天的记录。

<p align="center">
  <img src="docs/screenshots/paw/mac-home.png" width="318" alt="Mac 菜单栏首屏，开始专注、改时长和待办">
  <img src="docs/screenshots/paw/windows-home.png" width="318" alt="Windows 托盘首屏，开始专注、改时长、待办和更多">
</p>

Both apps work offline in English and Simplified Chinese. Choose **Duration** to change the next session, then press the focus button. Close the card to keep working. Select **More** for records, desktop controls and settings.

## One task, several sessions · Mac 上的「我的待办」

写下任务，按回车开始专注。只想先记下来，按 **⌘ Return** 或点 **只记下来**。计时中点 **＋ 记一件**，输入后点 **记下**，原来的计时继续。结束本轮后，点 **已保存 · 查看记录** 就能回顾这次专注。

打开爪印，点 **待办** 查看清单。昨天写了 18 分钟周报，后来又记了三件事。今天点 **接着做**，就能带回「写周报」和「核对渠道差异」。可以换一件、改时长或直接点开始。

<p align="center">
  <img src="docs/screenshots/paw/mac-todos.png" width="307" alt="我的待办，写周报保留下一步和已投入的 18 分钟">
  <img src="docs/screenshots/paw/mac-todo-history.png" width="307" alt="同一件事跨两天专注两轮，合计 33 分钟，能打开原手记">
</p>

Open **To-dos** at the bottom of the paw menu. Press **⌘ Return** to save a task for later, or **Return** to start focusing. **Continue** brings back your pinned task or the last open to-do you worked on. New captures leave your current timer and your place intact. To-dos stay on this Mac. You choose when to mark a task complete and whether its title goes into the focus record. [操作与隐私说明](docs/mac-todos.md)

### Windows · 爪印日历与专注记录

点今天的时长，再选 **爪印日历**。在月历里找有记录的日子，或从周图点进某一天，查看每轮的结果和手记。上午专注 18 分钟，下午再做 7 分钟，今天就有一枚整印。暂停和休息不计入专注。

[Windows 1.14.0](docs/releases/windows-v1.14.0.md) lets you pick a day in the paw calendar and revisit its sessions. Count up from zero or choose a timer for the task at hand. Record your progress and leave the to-do open for tomorrow.

<p align="center">
  <img src="docs/screenshots/paw/windows-month.png" width="318" alt="Windows 爪印月历，选择日期查看当天的专注记录">
  <img src="docs/screenshots/paw/windows-week.png" width="318" alt="Windows 周图，按天回看专注时间和整印">
</p>

### Windows · 读原文、项目提醒与会议免扰

打开 **更多 → 陪我等 AI → 看看 AI 前沿**。点标题或 **读原文**，用浏览器查看来源。点 **问 AI** 可以先写问题，再核对实际发送的文字。错过邀请，从 **近期推荐** 找回文章。浏览文章不消耗模型额度。

Windows also opens the original article in your browser. Revisit recent recommendations or draft a question and review the text before sending it to Codex. You can also attach a project reminder to a to-do or silence bubbles for a meeting while your timer keeps running.

<p align="center">
  <img src="docs/screenshots/paw/windows-wait.png" width="292" alt="陪我等 AI，写下核对项后可加入待办、提问或浏览公开资料">
  <img src="docs/screenshots/paw/windows-todos.png" width="292" alt="我的待办，下一步和两轮专注的累计时长">
</p>

<p align="center">
  <img src="docs/screenshots/paw/windows-project.png" width="292" alt="在项目中保存一条检查离线模式的提醒，并关联待办">
  <img src="docs/screenshots/paw/windows-meeting.png" width="292" alt="会议免扰，已选一小时，可提前结束">
</p>

</details>

<details>
<summary>Choose which AI tasks can interrupt you · 任务提醒、陪等与核对</summary>

## Task alerts · 只提醒你关心的事

普通任务、定时任务和自动化任务正常结束，默认只留记录。即使接连完成 12 轮，也不会弹气泡或增加未读。有明确的失败、中断或待确认信号时，栗子会优先提醒。

| 平台 | 在爪印里开启 | 只等某一轮 | 回看普通结果 |
| --- | --- | --- | --- |
| [Mac](docs/mac-ai-wait.md#哪些事会打扰我) | 更多 → 提醒与聊天 → 任务提醒 | 在「正在关注」中点「完成时提醒」 | 静默完成 |
| [Windows](Windows/TRIAL.txt) | 更多 → 任务提醒 → 选择来源 | 未设本轮提醒 → 完成时提醒 → 保存本轮设置 | 最近记录 |

Mac 可以关注 Codex 和 Devin Local。Codex 的自动任务和额度提醒共用一个后台读取进程。只开额度提醒时，检查完就释放。待确认提醒需另行授权。Windows 的任务来源有本机 Codex 和本机脚本，两者默认关闭。只有脚本可以报告待确认。

**Windows 任务提醒**　失败或中断可逐条点「知道了」。可单独开启本机 Codex 额度提醒。点掉栗子的额度气泡，托盘里那条未读也会消失。气泡自己收起时，低额度和重置提醒会在专注区下方留一行。看完收起小卡即可。待确认和带验收项的任务可选「稍后处理」，徽标会保留。清理已读记录需要单独确认。

<p align="center">
  <img src="docs/screenshots/paw/mac-alerts.png" width="274" alt="Mac 示例，只有一条待确认消息，12 轮普通完成已折叠">
  <img src="docs/screenshots/paw/windows-alerts.png" width="350" alt="Windows 示例，最近记录按会话合并显示 12 轮普通完成"><br>
  <sub>两端使用示例任务。12 轮普通完成都能回看，只有 Mac 示例中的待确认事项计入未读。</sub>
</p>

Choose **Notify when done** for one running turn. Routine results stay in **Quiet completions** on Mac and **Recent turns** on Windows. On Mac, enable Codex or Devin Local in **More → Alerts & chat → Task alerts**. On Windows, open **More → Task alerts** to select local Codex or scripts. Choose **No turn alert** or **Watching** to edit a reminder, then select **Save for this turn**. Codex allowance alerts are optional and separate from task alerts. Close an allowance bubble once to clear its unread notice in the tray.

## While AI works on Mac · 在 Mac 上等 AI

**专注和等待各自计时。** 点 **陪我等 AI**，专注不会暂停。点 **详情** 记下验收时要看的地方，或选一轮 Codex 任务。**不等了** 只结束等待。**暂停提醒** 保留爪印标记。

**照看电脑** 在 **更多 → 提醒与聊天** 里，默认关闭。打开后，电脑持续繁忙时，时景会减少动画并在方便时提示你。可自己查看原因，或先编辑摘要再问 Codex。时景不会删除文件或结束进程。3.15 新增[桌宠建议和重任务协调](docs/mac-work-gate.md)，仅限单独接入、经你授权的动作。[本机检查与授权说明](docs/mac-ai-wait.md#照看电脑)

<p align="center">
  <img src="docs/screenshots/paw/mac-help.png" width="294" alt="分别选择任务提醒、聊一句或照看电脑">
  <img src="docs/screenshots/paw/mac-concurrent.png" width="294" alt="同时专注和等待，停止等待不影响专注">
</p>

**Try it offline.** Open the paw menu and choose **Wait for AI**. Write down one thing you want to check when the result arrives. For example, “Can I still find a pending request after closing the bubble?” You can return to that note when you review the work.

**Mac 3.15.0**　电脑忙时，栗子可以提示内存吃紧，把已授权的编译或模拟器启动留到电脑空下来再做。它也会偶尔介绍适合当下的功能。[看看怎么开启](docs/mac-work-gate.md)

Chestnut can warn you about resource pressure, hold opted-in local builds until the Mac settles, and occasionally suggest useful features. [Get the optional launcher and setup guide](docs/mac-work-gate.md).

**手动绑定或留了验收项的任务** 在完成时仍会提醒，不必再点铃铛。待确认提醒、额度提醒和登录启动可以分别开启。[如何调整完成提醒](docs/mac-ai-wait.md#哪些事会打扰我)

**Devin usage** can time out after a macOS launch. Check the last refresh time and use **Task alerts → Settings → Check connections** or `/usage` in Devin. Task alerts work independently.

[等候小聊、权限与用量说明](docs/mac-ai-wait.md) · [Release notes · 3.15.0 更新记录](docs/releases/v3.15.0.md) · [SHA-256](https://github.com/Sealdot/focus-garden/releases/download/v3.15.0/SHA256SUMS.txt)

</details>

<details>
<summary>Read a paper and ask Codex a question · 看论文和技术文章，带着问题回来</summary>

## AI news · 等 AI 时，和栗子聊篇新论文

<p align="center">
  <img src="docs/screenshots/waiting/invitation.png" width="296" alt="栗子分享一篇跨层共享 KV 缓存的论文，附来源、日期和让 Codex 讲讲按钮">
</p>

**Windows**　点 **爪印 → 更多 → 陪我等 AI → 看看 AI 前沿**，选「只看这一次」或「关注并看一条」。点「查看内容」可以先编辑问题，确认发送才会尝试使用本机商店版 Codex 的 ChatGPT 订阅。读回答时收起小卡，点首页「继续阅读」可回到原处。本版用离线资料测试，真实账号问答尚未实测。

**Mac**　从 **爪印 → 更多 → 提醒与聊天 → 聊一句 → 看看 AI 前沿** 进去。可以只看一条，也可以点 **关注并看一条**。等任务满 5 分钟，手边空下来时，栗子会从近两周的论文和技术博客里挑一条，带上日期和出处。

点标题看来源，点 **让 Codex 讲讲** 听解释。想追问，直接在小卡里发下一句。读文章和换一条都不消耗模型额度。发问使用本机 Codex 登录的 ChatGPT 订阅。附带项目资料时会先让你确认。[看看完整流程](docs/mac-ai-wait.md#聊一句)

On Mac, open **More → Alerts & chat → Chat → Explore AI news** to read one story or follow along. Chestnut can bring up a recent paper or engineering post during a quiet moment while you wait. Pick **Ask Codex** to discuss it and keep asking questions in the same card.

<p align="center">
  <img src="docs/screenshots/waiting/frontier.png" width="310" alt="栗子从真实论文引出跨层共享 KV 缓存的话题">
  <img src="docs/screenshots/waiting/follow-up.png" width="310" alt="模拟回复和可以直接发送的追问">
</p>

| What you want · 想做什么 | Where to start · 从哪里开始 |
| --- | --- |
| Watch a task · 任务提醒 | Choose **Notify when done** for a single turn. Approval alerts require a separate opt-in to install hooks. |
| Take a short break · 换换脑子 | **聊一句 → 看看 AI 前沿 → 关注并看一条**。栗子会从近两周的技术文章和论文里挑一条，附上出处。也可只看一次。 |
| Review a result · 留到验收 | **Chat → … → Review note**. Save a check for this task or remember it for the next time you work on this project. |
| Ask a question · 追问一句 | 点 **讲讲原理**，或输入问题后直接发送。回答留在小卡，能接着聊。用本机 Codex 的 ChatGPT 订阅。随时可选 **查看内容** 编辑、复制，附带项目资料时先预览。 |

**Your choice.** New installs start with no saved interests. Alerts, idle invitations and use of project names and task titles are separate opt-ins. On Mac, Chestnut fetches public Hugging Face and NVIDIA feeds only when you ask or after you opt in. Stories are selected locally. Only explicit questions use your current ChatGPT plan. No separate API key is required. The screenshots show a [paper on shared KV caches](https://huggingface.co/papers/2612.40502) with a sample reply.

</details>

<details>
<summary>Coffee, paw prints and the changing sky · 咖啡、爪印与桌宠装扮</summary>

## Morning coffee · 来杯咖啡

<img src="docs/screenshots/companion/coffee.gif" align="right" width="280" alt="A pixel kettle pours coffee. Four gold marks light up as focus advances and the coffee slowly runs out. Accelerated example.">

Click the empty cup beside the cat and choose **Brew coffee**. The kettle pours, the cream settles and the steam fades. The first cup of the morning gets a stretch and a greeting.

**Coffee follows the clock.** Choose 30, 60 or 90 minutes in **More → Chestnut & desktop**. The default is 60. Changes apply to the next cup. Sleep, breaks and pauses all count. Once the cup is empty, choose **Brew again**.

**Focus lights the saucer.** Start a 25-minute session with a fresh coffee. When the fourth mark lights, the cup still has more than half its coffee. The animation speeds up the hour.

点桌宠旁的空杯选「来杯咖啡」。咖啡随时间变少，杯碟上的四格显示本轮专注进度。[查看喝完时间和猫咪的回应](docs/focus-companion.md#来杯咖啡)。

<br clear="right">

## Daily paw prints

**See today’s progress.** The idle menu bar shows a paw and your saved time. A running timer takes priority. Choose **More → Chestnut & desktop → Desktop → Icon only when idle** to hide the total.

**Fill the mat together.** Every 25 minutes of saved focus earns a print, even across shorter sessions. The cat gets a cookie at 50 minutes, a cushion at 75 and a blanket at 100. Additional minutes keep counting. Select **Paw calendar** to revisit any day or view the week.

**Decorate the desk.** Choose a moss rug after 30 minutes of lifetime focus, a bookcase at 3 hours or a twilight theme at 6 hours. Combine any unlocked items in **Style**.

[Read about daily totals, milestones and the calendar](docs/daily-paws.md)

## A focus block at a glance

| Ready | In progress | Paused | Saved |
| :---: | :---: | :---: | :---: |
| ![Start](docs/screenshots/companion/coffee/idle.png) | ![Two marks on the saucer](docs/screenshots/companion/coffee/half.png) | ![Pause mark](docs/screenshots/companion/coffee/paused.png) | ![Four marks after saving](docs/screenshots/companion/coffee/done.png) |
| Choose a duration | Tap the cup for your task | Keep your place | Rest or start again |

Each quarter of a countdown lights a mark on the saucer. Pausing holds the lights steady. The last one lights briefly after the finished session saves. Finishing a full session saves a picture of the room. Choose a 1, 5 or 15 minute break when you are ready. Breaks never start another focus session automatically.

### Make the cat yours

<img src="docs/screenshots/style.png" align="right" width="252" alt="Style panel with the calico coat, mint cup, flower and a locked star">

In **This desktop** or **All desktops**, drag the cat to any connected display to save its position. If the pointer passes through it, choose **Paw menu → Enable clicks** first.

Choose **More → Chestnut & desktop → Change appearance** to change your cat’s name, coat, cup or charm. These choices stay on your Mac. Saved photos keep their original look.

Your plant grows and charms unlock as you accumulate focus time, even on days you finish early. Reading counts just as much as typing.

| Charm | Total focus time |
| --- | --- |
| Scarf | First saved second |
| Flower | 25 minutes |
| Star | 2 hours |

<br clear="right">

### Controls

| While using the desktop | In the open paw menu |
| --- | --- |
| Click the cat to pet it | Heart button or ⌘P |
| Click an empty cup and choose Brew coffee | Brew coffee and the duration menu |
| Click the cup to check time | Check cup or ⌘I |
| Right-click to hide or enable click-through | Use **Bring Chestnut back** or **Enable clicks** on the home page |
| Drag the artwork or pinch to scale | Choose a size between 50% and 200% |
| Work or rest with the menu closed | Pause, resume, stop early, skip rest or repeat a duration |

The shortcuts work in **More → Chestnut & desktop**. The app reads elapsed time since input for its idle pose. It does not need the contents of your keystrokes. There is no requirement to install a keyboard monitor.

## Local skies · 桌宠天气与月相

<p align="center">
  <img src="docs/screenshots/companion/local-sky.png" width="750" alt="The same cat at sunrise, noon and sunset, in rain, snow and a thunderstorm, then under first quarter, full and last quarter moons">
</p>

**More → Chestnut & desktop → Change appearance → Local weather** follows your approximate location after you allow access. Only the Sun appears during daylight. At sunset the Moon takes its place. When below the horizon, it stays low in the scene to show the phase. Distance changes the size of each disk slightly, and the illuminated part of the Moon changes through the month. The picture above uses a sample location and simulated weather on different wallpapers.

**Local weather is off by default.** When enabled, the Mac sends coordinates rounded to 0.1° to [Open-Meteo](https://open-meteo.com/) about every 20 minutes while the pet is shown. The app keeps coordinates in memory only. Weather data is adapted into pixel art under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). See the provider’s [terms and privacy information](https://open-meteo.com/en/terms) for logging and non-commercial API use.

Without location, the sky follows the local clock and the Moon still follows the date. **Day & night** starts on. Turning it off also switches off weather. Low Power Mode and Reduce Motion freeze the animation while positions continue to update.

点击**更多 → 桌宠与外观 → 装扮 → 本地天气**，允许定位后即可看到当地天空。白天看太阳，夜晚看月亮，月相随日期变化。天气默认关闭，未授权时仍可离线使用。[查看更新频率、隐私和使用说明](docs/focus-companion.md#桌宠天气与月相)。

</details>

<details>
<summary>Music, calls and multiple displays on Mac · 听歌、开会、音量保护与多屏</summary>

## Music and meetings · 环境感知

<img src="docs/screenshots/companion/listening.gif" align="right" width="250" alt="The cat wears mint headphones as pixel notes float by, sitting during desk work and lying down during focus">

Open **More → Settings → Focus preferences → Environment**. The cat puts on headphones during sustained playback from supported music apps. During a call it slips away and the timer keeps running. Choose **Show for this call** to bring it back early. Both features start on. You can turn them off separately.

The app checks local audio stream activity, without recording sound or reading track or page titles. Add a running player or calling app if yours is missing. Browser music is optional because videos also count. Calls without an active microphone may go undetected. Voice messages and apps that keep streams open may trigger the effect.

**菜单栏爪印 → 更多 → 设置 → 专注与陪伴 → 环境感知**。听歌时猫咪戴上耳机，开会时暂时隐藏。工作和专注时都能用。[如何添加应用、识别网页音乐和控制会议隐藏](docs/focus-companion.md#环境感知)。

<br clear="right">

## Volume protection on Mac · 音量保护

从 **爪印 → 更多 → 音量保护** 开启，默认关闭。切换应用、换输出设备或唤醒时，时景会把超过上限的系统音量调低。智能模式保留之后的手动调整。拔下耳机切到外放时，默认尝试静音，不能保证切换瞬间完全无声。需要恢复声音时请用系统控制中心。右键点爪印可暂停保护 15 分钟。[耳机切换、应用规则和隐私](docs/mac-volume.md)

On Mac, choose **More → Volume protection**. Protection is off by default. It can lower the system output or try to mute speakers when headphones disconnect. Use Control Center to unmute. Smart mode keeps manual changes until the next check. Right-click the paw to pause protection for 15 minutes.

## Choose where the cat appears · 显示范围

<img src="docs/screenshots/companion/display-scope-en.png" align="right" width="254" alt="Focus settings with All desktops selected">

Open the **More → Settings → Focus preferences → Display scope** or right-click the cat and choose **Display scope**. The choice stays on this Mac.

- **This desktop** is the default. Choose it again on another desktop to move the cat there. On launch, the cat uses the current desktop.
- **All desktops** keeps one cat in the same screen position across Spaces.
- **Follow current screen** keeps the cat in place when you open, move or resize apps. Leave the pointer on another screen for about half a second and the cat follows, even onto an empty desktop.

Drag the cat to choose its relative position across screens. The cat remembers that spot on restart. Leaving follow mode restores your separate fixed position. If you used **Follow active window**, the new behavior takes effect automatically.

Tracking stops while the cat is hidden. This feature uses only the pointer position and display layout. Full-screen visibility depends on macOS and the app.

从**菜单栏爪印 → 更多 → 设置 → 专注与陪伴 → 显示范围**选择「跟随当前屏幕」。同屏打开或缩放应用时，猫咪留在原位。鼠标移到另一屏停留约半秒，猫咪就会跟过去。[查看中文图解](docs/focus-companion.md#桌宠显示范围)。

<br clear="right">

</details>

<details>
<summary>Mac focus history and privacy · 专注手记、工作室和隐私设置</summary>

## Pick up the last paragraph

<p align="center">
  <img src="docs/screenshots/paw/mac-home-en.png" width="246" alt="Focus Garden on Mac with an optional task and a 25-minute start button">
  &nbsp;
  <img src="docs/screenshots/companion/calendar.png" width="442" alt="Four paw prints at 100 minutes. Fifteen minutes writing a summary and ten finishing the last paragraph contributed the fourth print.">
</p>

You've spent 15 minutes writing a summary. Mark **Progress** and leave yourself one line, “Write the last paragraph.” Next time, select the recent task in the input field and choose **Duration → Stopwatch**, then **Start stopwatch**. Finish in ten minutes on the same day and those two short sessions earn a paw print together. The calendar keeps both the effort and the result.

<img src="docs/screenshots/companion/check-in.png" width="232" align="right" alt="A single focus check-in offers Refocus, Allow here and Pause">

**Start from the menu bar.** Leave the task blank for a one-click start. Choose 5, 10, 15, 20, 25, 30 or 50 minutes, set a custom duration, or count up from zero. More → Settings sets your personal default. Picking a shorter session once keeps that default intact.

**Check the cup.** Click the desktop cup to recall the time and task. Hide task text in settings when sharing your screen.

**Ask for a gentle nudge.** Pick an app and a delay. After 90 continuous seconds by default, the cat offers to bring you back, allow the app for this session or pause. At most one distraction nudge appears per session. A separate return check lets you keep or exclude time away. Reading quietly still counts unless you decide otherwise.

**Save first, reflect later.** Optionally mark **Done**, **Progress** or **Interrupted**. Revisit the day in **Paw calendar**. You can change your answer there.

<br clear="right">

**Privacy by default.** Focus sessions and local notes work without an account. App reminders, idle check-ins, website rules and on-device topic matching are all off by default. The optional website beta requests the front tab URL from Safari or Chrome during focus, matches your domains locally and keeps no browsing log. The optional on-device topic check compares your task with a work topic you supply. For Codex questions, you can review and edit the text before sending it to the service. See the [Mac guide](docs/focus-companion.md) for permissions and sync details.

## Working in Studio

**Open Studio from the paw.** Choosing **More → My sessions → Open Studio** closes the menu and brings back the same window, including when it was minimized. The menu opens again on the next click.

**Focus and history.** Studio opens on **Focus**. Before starting, click the project name at the bottom to switch projects or create one. Click the digits to change the timer and add a task if you like. **History** automatically records time spent, excluding pauses. End early and those minutes still count. Open any session to write a note or plan your next step.

| Focus | History |
| :---: | :---: |
| ![The compact Studio with a 25-minute timer and an optional task](docs/screenshots/focus.png) | ![Three sessions totaling 62 minutes, including an early stop](docs/screenshots/history.png) |

**Switch language as you work.** Select the globe in the menu or Studio for English, Simplified Chinese or the system language. Your timer keeps running and your own text stays as written. Use **More** in Studio for projects, the room, photos and sync.

[Read the workflow and verification notes](docs/studio-3.2.md)

</details>

<details>
<summary>Continue on iPhone with a local build · Mac 与 iPhone 开发版配对</summary>

## Continue on iPhone · 在手机上接着专注

Start on Mac and pause on iPhone. On a trusted Wi-Fi network, choose **Paw menu → More → Connect iPhone** on the Mac and enter the six digits on your phone. Pairing is optional. The Mac app works on its own.

Mac 端打开 **爪印 → 更多 → 连接 iPhone**，在 iPhone 的 **连接 Mac** 中输入匹配码。连上后可以接着计时、查看相片和补写进展。手机原有资料单独保留。[配对与断开连接](docs/nearby-sync.md) · [iPhone 使用指南](docs/phone-focus.md)

The [Mac ZIP](https://github.com/Sealdot/focus-garden/releases/download/v3.15.0/FocusGarden-3.15.0-Mac.zip) includes the desktop app. To build iPhone 3.2.0 (10) from source, open the Xcode project, choose **GardenPhone** and set up signing for both **GardenPhone** and **GardenWidget**. Use iOS 17 or later. The widget needs the same App Group on both targets to read progress.

</details>

## Build locally

For Windows, follow the [Windows build and test guide](Windows/README.md). The steps below build the Apple clients.

The [Mac and iPhone design guide · 双端设计规范](docs/design-system.md) lists the shared type, color and control rules. Run `python3 Tests/design_contract.py` to check them before rendering the native views.

Use a Mac with full Xcode, its command-line tools and Python 3. The Xcode project is included. XcodeGen is only needed to regenerate it after editing [project.yml](project.yml).

```sh
git clone https://github.com/Sealdot/focus-garden.git
cd focus-garden
xcodebuild -project FocusGarden.xcodeproj -scheme GardenMac \
  -configuration Release -destination 'generic/platform=macOS' \
  -derivedDataPath .build/mac/Derived -jobs 2 build
open -n -g .build/mac/Derived/Build/Products/Release/FocusGarden.app \
  --args --library brew-preview
```

The optional `--library brew-preview` flag keeps the trial separate from the default library, preferences and credentials. Use the same name to resume it. Use a different plain name for another trial. Quit that instance before launching another copy. If macOS declines the downloaded ad hoc build, use the source build above. The download does not have Developer ID signing or Apple notarization.

### Verify a checkout

```sh
Tests/check_mac.sh
Tests/check_nearby.sh
python3 -m unittest discover -s Tests -p 'test_server*.py' -v
```

The Mac suite runs an isolated client, checks the clock and companion, drives native controls in both languages, times a real 30-second session and builds a universal release. The menu stress test mounts and releases 300 offscreen panels across 30 sessions. Set `GARDEN_IDLE_SECONDS=300` when running `Tests/check_mac.sh` to add five minutes of idle sampling. See `residency.log` in the reported artifacts directory for live view counts and physical footprint in MiB.

For an all-day check, measure the signed app separately. Use a new named library first. Repeat with task and allowance alerts enabled and include GardenStatus and its Codex children in the total. Compare the same settings and display state over time. Menus alone do not exercise those processes.

See the [3.3 verification notes](docs/daily-paws.md#verification).

### Data and optional sync

The client saves sessions, notes, queued changes and original images locally. Pairing is optional.

[iPhone 使用指南](docs/phone-focus.md) · 本地开发版可直接开始 25 分钟专注、接续正计时和补写进展。

**Mac 3.15.0 and the iPhone 3.2.0 development build** support direct pairing on the same trusted network. Choose **Paw menu → More → Connect iPhone**, then enter the six digits in **连接 Mac** on iPhone. You can choose your own code on the Mac. The phone keeps its previous local library separate. See [局域网配对与数据安全](docs/nearby-sync.md) for access, reconnection and data handling. Run `Tests/check_nearby.sh` to check this path using two isolated stores on a Mac.

**Optional development server.** For a separate Python and SQLite experiment, use this checkout's mock profile and a new named client library.

```sh
Scripts/studioctl validate --config Config/mock.json
Scripts/studioctl start --config Config/mock.json
Scripts/studioctl pair-code --config Config/mock.json
# After the experiment
Scripts/studioctl stop --config Config/mock.json
```

Open **Studio → More → Sync and library → Advanced · Connect to a server** and use the loopback address `http://127.0.0.1:8743` and the one-time code. Keep the service local. Keep pairing codes, data folders and backups private. The coffee, break and desktop appearance stay on this Mac. The iPhone and widget targets are available in source. Pairing tests use two isolated libraries on one Mac. Physical device pairing remains unverified.

## Design and validation

Read about the [Mac companion](docs/focus-companion.md), [daily paw prints in 3.3](docs/daily-paws.md) and the [Studio workflow in 3.2](docs/studio-3.2.md). The following documents capture the earlier 3.1 research, design and verification baseline.

| Document | What to look for |
| --- | --- |
| [Research and field study](docs/research.md) | Nine references, paid models, evidence boundaries and a proposed twelve-person study |
| [Product specification](docs/product.md) | Release decisions, eligibility, privacy, exceptions and success measures |
| [Interaction design](docs/interaction.md) | State diagram, layout, gestures, keyboard behavior and recovery |
| [User story map](docs/stories.md) | Eighteen stories connected to requirements and checks |
| [Test cases](docs/tests.md) | Automated procedures, manual steps and expected results |
| [Verification report](docs/verification.md) | Environment, observations, limitations and remaining work |

## Source guide

- [App](App) contains the Mac companion, coffee timer, menu, artwork and shared studio views.
- [MacStatus](MacStatus) contains the Mac XPC service for task status, opt-in approval hooks, usage checks and confirmed Codex questions.
- [Shared](Shared) contains focus sessions, monotonic clock handling, local storage and optional sync.
- [Server](Server) and [Scripts](Scripts) contain the local service and administration tools.
- [System](System) and [Widget](Widget) contain existing Apple integration targets.
- [Windows](Windows/README.md) covers the Windows tray app, local data, builds and tests.
- [Tests](Tests) contains native acceptance checks, rendering tools and backend tests.

Issues are welcome with the OS version, build, reproduction steps and expected result. Use a clean trial library and remove private material from any attachments.
