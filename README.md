<p align="center">
  <img src="docs/art/mac-icon.png" width="124" alt="Focus Garden for Mac. A sleeping orange tabby against green hills">
</p>

<h1 align="center">Focus Garden · 时景</h1>

<p align="center">
  <strong>A pixel cat that remembers where you left off.</strong><br>
  Start a focus session, brew a coffee or let Chestnut watch for an AI task to finish.<br>
  <strong>专注时，栗子陪你泡杯咖啡。等 AI 时，让它帮你留意结果。</strong>
</p>

<p align="center">
  <strong><a href="https://github.com/Sealdot/focus-garden/releases/download/v3.9.0/FocusGarden-3.9.0-Mac.zip">Download 3.9.0 · 下载 Mac 版</a></strong>
  · <a href="https://github.com/Sealdot/focus-garden/releases/tag/v3.9.0">What's new · 版本说明</a>
  · <a href="docs/focus-companion.md">中文使用指南</a>
  · <a href="#install-on-mac">Install</a>
  · <a href="#build-locally">Build from source</a>
</p>

<p align="center">3.9.0 · macOS 14+ · Apple silicon &amp; Intel · English &amp; 简体中文 · Offline focus timer</p>

<p align="center">
  <a href="Windows/README.md">Windows developer handoff · Windows 开发交接包</a><br>
  <sub>Source references and test cases only · Windows 版待开发，暂无安装包</sub>
</p>

## While AI works · 等 AI 的时候

**Try it offline.** Open the paw menu and choose **Wait for AI**. Write down one thing you want to check when the result arrives. For example, “Can I still find a pending request after closing the bubble?” You can return to that note when you review the work.

**想让栗子主动报信？** 点 **菜单栏爪印 → 自动报信**，选择本机的 Codex 或 Devin Local。之后照常交代任务，不必逐条选择。点气泡就能查看回执和留给自己的检查项。待确认提醒、额度提醒和登录启动可以分别开启。

<p align="center">
  <img src="docs/screenshots/waiting/project.png" width="310" alt="栗子根据示例任务提出一个可以留到验收的问题">
  <img src="docs/screenshots/waiting/interests.png" width="310" alt="用自选的英语话题换换脑子，选择多来点或少聊这个">
</p>

| What you want · 想做什么 | Where to start · 从哪里开始 |
| --- | --- |
| Watch a task · 任务报信 | **Paw menu → Auto alerts**. Follow recent local Codex or Devin tasks. Approval alerts require a separate opt-in to install hooks. |
| Take a short break · 换换脑子 | **和栗子聊聊 → 偏好**。写下一个兴趣，或允许栗子在等待时主动问一句。同一批任务只邀请一次，忽略后不追问。 |
| Review a result · 留到验收 | **Talk to Chestnut → Project**. Save a check for this task or remember it for the next time you work on this project. |
| Ask a question · 追问一句 | **问 Codex · 先预览**。编辑发送内容，逐次确认后使用本机 Codex 的 ChatGPT 订阅。回答直接回到小卡。也可复制问题，自行发给 Devin。 |

**Your choice.** New installs start with no saved interests. Alerts, idle invitations and use of project names and task titles are separate opt-ins. Suggestions run locally. Each question you send to Codex uses your existing subscription. No API key is required. The two cards above use sample tasks and interests.

**Devin usage** can time out after a macOS launch. Check the last refresh time and use **Auto alerts → Settings → Check connections** or `/usage` in Devin. Task alerts work independently.

[等候小聊、权限与用量说明](docs/mac-ai-wait.md) · [Release notes · 3.9.0 更新记录](docs/releases/v3.9.0.md) · [SHA-256](https://github.com/Sealdot/focus-garden/releases/download/v3.9.0/SHA256SUMS.txt)

## Continue on iPhone · 在手机上接着专注

Start on Mac and pause on iPhone. On a trusted Wi-Fi network, choose **Paw menu → Connect iPhone** on the Mac and enter the six digits on your phone. Pairing is optional. The Mac app works on its own.

Mac 端打开 **爪印 → 连接手机**，在 iPhone 的 **连接 Mac** 中输入匹配码。连上后可以接着计时、查看相片和补写进展。手机原有资料单独保留。[配对与断开连接](docs/nearby-sync.md) · [iPhone 使用指南](docs/phone-focus.md)

The [Mac ZIP](https://github.com/Sealdot/focus-garden/releases/download/v3.9.0/FocusGarden-3.9.0-Mac.zip) includes the desktop app. To build iPhone 3.2.0 (10) from source, open the Xcode project, choose **GardenPhone** and set up signing for both **GardenPhone** and **GardenWidget**. Use iOS 17 or later. The widget needs the same App Group on both targets to read progress.

## Morning coffee · 来杯咖啡

<img src="docs/screenshots/companion/coffee.gif" align="right" width="280" alt="A pixel kettle pours coffee. Four gold marks light up as focus advances and the coffee slowly runs out. Accelerated example.">

Click the empty cup beside the cat and choose **Brew coffee**. The kettle pours, the cream settles and the steam fades. The first cup of the morning gets a stretch and a greeting.

**Coffee follows the clock.** Choose 30, 60 or 90 minutes in the [paw menu](docs/screenshots/companion/coffee/menu-en.png). The default is 60. Changes apply to the next cup. Sleep, breaks and pauses all count. Once the cup is empty, choose **Brew again**.

**Focus lights the saucer.** Start a 25-minute session with a fresh coffee. When the fourth mark lights, the cup still has more than half its coffee. The animation speeds up the hour.

点桌宠旁的空杯选「来杯咖啡」。咖啡随时间变少，杯碟上的四格显示本轮专注进度。[查看喝完时间和猫咪的回应](docs/focus-companion.md#来杯咖啡)。

<br clear="right">

## Music and meetings · 环境感知

<img src="docs/screenshots/companion/listening.gif" align="right" width="250" alt="The cat wears mint headphones as pixel notes float by, sitting during desk work and lying down during focus">

Open **paw menu → gear → Environment**. The cat puts on headphones during sustained playback from supported music apps. During a call it slips away and the timer keeps running. Choose **Show for this call** to bring it back early. Both features start on. You can turn them off separately.

The app checks local audio stream activity, without recording sound or reading track or page titles. Add a running player or calling app if yours is missing. Browser music is optional because videos also count. Calls without an active microphone may go undetected. Voice messages and apps that keep streams open may trigger the effect.

**菜单栏爪印 → 齿轮 → 环境感知**。听歌时猫咪戴上耳机，开会时暂时隐藏。工作和专注时都能用。[如何添加应用、识别网页音乐和控制会议隐藏](docs/focus-companion.md#环境感知)。

<br clear="right">

<p align="center">
  <img src="docs/screenshots/companion/local-sky.png" width="750" alt="The same cat at sunrise, noon and sunset, in rain, snow and a thunderstorm, then under first quarter, full and last quarter moons">
</p>

## Local skies · 桌宠天气与月相

**Paw menu → Style → Local weather** follows your approximate location after you allow access. Only the Sun appears during daylight. At sunset the Moon takes its place. When below the horizon, it stays low in the scene to show the phase. Distance changes the size of each disk slightly, and the illuminated part of the Moon changes through the month. The picture above uses a sample location and simulated weather on different wallpapers.

**Local weather is off by default.** When enabled, the Mac sends coordinates rounded to 0.1° to [Open-Meteo](https://open-meteo.com/) about every 20 minutes while the pet is shown. The app keeps coordinates in memory only. Weather data is adapted into pixel art under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). See the provider’s [terms and privacy information](https://open-meteo.com/en/terms) for logging and non-commercial API use.

Without location, the sky follows the local clock and the Moon still follows the date. **Day & night** starts on. Turning it off also switches off weather. Low Power Mode and Reduce Motion freeze the animation while positions continue to update.

点击[爪印 → 装扮 → 本地天气](docs/screenshots/companion/local-sky-settings.png)，允许定位后即可看到当地天空。白天看太阳，夜晚看月亮，月相随日期变化。天气默认关闭，未授权时仍可离线使用。[查看更新频率、隐私和使用说明](docs/focus-companion.md#桌宠天气与月相)。

## Choose where the cat appears · 显示范围

<img src="docs/screenshots/companion/display-scope-en.png" align="right" width="254" alt="Focus settings with All desktops selected">

Open the **paw menu → gear → Display scope** or right-click the cat and choose **Display scope**. The choice stays on this Mac.

- **This desktop** is the default. Choose it again on another desktop to move the cat there. On launch, the cat uses the current desktop.
- **All desktops** keeps one cat in the same screen position across Spaces.
- **Follow current screen** keeps the cat in place when you open, move or resize apps. Leave the pointer on another screen for about half a second and the cat follows, even onto an empty desktop.

Drag the cat to choose its relative position across screens. The cat remembers that spot on restart. Leaving follow mode restores your separate fixed position. If you used **Follow active window**, the new behavior takes effect automatically.

Tracking stops while the cat is hidden. This feature uses only the pointer position and display layout. Full-screen visibility depends on macOS and the app.

从**菜单栏爪印 → 齿轮 → 显示范围**选择「跟随当前屏幕」。同屏打开或缩放应用时，猫咪留在原位。鼠标移到另一屏停留约半秒，猫咪就会跟过去。[查看中文图解](docs/focus-companion.md#桌宠显示范围)。

<br clear="right">

## Pick up the last paragraph

<p align="center">
  <img src="docs/screenshots/companion/continue.png" width="246" alt="Continue brings back the last paragraph. The personal default is 25 minutes and the previous session was 15 minutes.">
  &nbsp;
  <img src="docs/screenshots/companion/calendar.png" width="442" alt="Four paw prints at 100 minutes. Fifteen minutes writing a summary and ten finishing the last paragraph contributed the fourth print.">
</p>

You've spent 15 minutes writing a summary. Mark **Progress** and leave yourself one line, “Write the last paragraph.” Next time, click **Continue** and **Count up**. Finish in ten minutes and those two short sessions earn a paw print together. The calendar keeps both the effort and the result.

<img src="docs/screenshots/companion/check-in.png" width="232" align="right" alt="A single focus check-in offers Refocus, Allow here and Pause">

**Start from the menu bar.** Leave the task blank for a one-click start. Choose 5, 10, 15, 20, 25, 30 or 50 minutes, set a custom duration, or count up from zero. The gear sets your personal default. Picking a shorter session once keeps that default intact.

**Check the cup.** Click the desktop cup to recall the time and task. Hide task text in settings when sharing your screen.

**Ask for a gentle nudge.** Pick an app and a delay. After 90 continuous seconds by default, the cat offers to bring you back, allow the app for this session or pause. At most one distraction nudge appears per session. A separate return check lets you keep or exclude time away. Reading quietly still counts unless you decide otherwise.

**Save first, reflect later.** Optionally mark **Done**, **Progress** or **Interrupted**. Revisit the day in **Paw calendar**. You can change your answer there.

<br clear="right">

**Privacy by default.** Focus sessions and local notes work without an account. App reminders, idle check-ins, website rules and on-device topic matching are all off by default. The optional website beta requests the front tab URL from Safari or Chrome during focus, matches your domains locally and keeps no browsing log. The optional on-device topic check compares your task with a work topic you supply. For Codex questions, you can review and edit the text before sending it to the service. See the [Mac guide](docs/focus-companion.md) for permissions and sync details.

## Install on Mac

1. Download the [Mac ZIP](https://github.com/Sealdot/focus-garden/releases/download/v3.9.0/FocusGarden-3.9.0-Mac.zip), unzip it and move **FocusGarden.app** to **Applications**. If upgrading, quit the previous version first.
2. Open **Focus Garden**. Look for the paw in the menu bar. The app runs without a Dock icon or a startup window.
3. Choose **Start** for 25 minutes or **Duration** for another length. You can work offline without an account or project setup.

This build is locally signed and has no Apple notarization. macOS may block the download from opening. You can [build the app locally](#build-locally) with Xcode. The release includes a [SHA-256 checksum](https://github.com/Sealdot/focus-garden/releases/download/v3.9.0/SHA256SUMS.txt).

## Daily paw prints

**See today’s progress.** The idle menu bar shows a paw and your saved time. A running timer takes priority. Choose **Desktop → Icon only when idle** to hide the total.

**Fill the mat together.** Every 25 minutes of saved focus earns a print, even across shorter sessions. The cat gets a cookie at 50 minutes, a cushion at 75 and a blanket at 100. Additional minutes keep counting. Select **Paw calendar** to revisit any day or view the week.

**Decorate the desk.** Choose a moss rug after 30 minutes of lifetime focus, a bookcase at 3 hours or a twilight theme at 6 hours. Combine any unlocked items in **Style**.

[Read about daily totals, milestones and the calendar](docs/daily-paws.md)

## Working in Studio

**One click from the menu to Studio.** Choosing **Open Studio** closes the menu and brings back the same window, including when it was minimized. The menu opens again on the next click.

**Focus and history.** Studio opens on **Focus**. Before starting, click the project name at the bottom to switch projects or create one. Click the digits to change the timer and add a task if you like. **History** automatically records time spent, excluding pauses. End early and those minutes still count. Open any session to write a note or plan your next step.

| Focus | History |
| :---: | :---: |
| ![The compact Studio with a 25-minute timer and an optional task](docs/screenshots/focus.png) | ![Three sessions totaling 62 minutes, including an early stop](docs/screenshots/history.png) |

**Switch language as you work.** Select the globe in the menu or Studio for English, Simplified Chinese or the system language. Your timer keeps running and your own text stays as written. Use **More** in Studio for projects, the room, photos and sync.

[Read the workflow and verification notes](docs/studio-3.2.md)

## A focus block at a glance

| Ready | In progress | Paused | Saved |
| :---: | :---: | :---: | :---: |
| ![Start](docs/screenshots/companion/coffee/idle.png) | ![Two marks on the saucer](docs/screenshots/companion/coffee/half.png) | ![Pause mark](docs/screenshots/companion/coffee/paused.png) | ![Four marks after saving](docs/screenshots/companion/coffee/done.png) |
| Choose a duration | Tap the cup for your task | Keep your place | Rest or start again |

Each quarter of a countdown lights a mark on the saucer. Pausing holds the lights steady. The last one lights briefly after the finished session saves. Finishing a full session saves a picture of the room. Choose a 1, 5 or 15 minute break when you are ready. Breaks never start another focus session automatically.

### Make the cat yours

<img src="docs/screenshots/style.png" align="right" width="252" alt="Style panel with the calico coat, mint cup, flower and a locked star">

In **This desktop** or **All desktops**, drag the cat to any connected display to save its position. If the pointer passes through it, choose **Paw menu → Click-through → Disable click-through** first.

Choose **Style** in the paw menu to change your cat’s name, coat, cup or charm. These choices stay on your Mac. Saved photos keep their original look.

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
| Right-click to hide or enable click-through | Use the desktop menu to show the pet or turn off click-through |
| Drag the artwork or pinch to scale | Choose a size between 50% and 200% |
| Work or rest with the menu closed | Pause, resume, stop early, skip rest or repeat a duration |

The shortcuts work while the paw menu is open. The app reads elapsed time since input for its idle pose. It does not need the contents of your keystrokes. There is no requirement to install a keyboard monitor.

## Build locally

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

The Mac suite runs an isolated client, checks the clock and companion, drives native controls in both languages, times a real 30-second session and builds a universal release. See the [3.3 verification notes](docs/daily-paws.md#verification).

### Data and optional sync

The client saves sessions, notes, queued changes and original images locally. Pairing is optional.

[iPhone 使用指南](docs/phone-focus.md) · 本地开发版可直接开始 25 分钟专注、接续正计时和补写进展。

**Mac 3.9.0 and the iPhone 3.2.0 development build** support direct pairing on the same trusted network. Choose **Paw menu → Connect iPhone**, then enter the six digits in **连接 Mac** on iPhone. You can choose your own code on the Mac. The phone keeps its previous local library separate. See [局域网配对与数据安全](docs/nearby-sync.md) for access, reconnection and data handling. Run `Tests/check_nearby.sh` to check this path using two isolated stores on a Mac.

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
- [Tests](Tests) contains native acceptance checks, rendering tools and backend tests.

Issues are welcome with the OS version, build, reproduction steps and expected result. Use a clean trial library and remove private material from any attachments.
