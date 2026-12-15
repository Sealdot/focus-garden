<p align="center">
  <img src="docs/art/mac-icon.png" width="124" alt="Focus Garden for Mac. A sleeping orange tabby against green hills">
</p>

<h1 align="center">Focus Garden · 时景</h1>

<p align="center">
  <strong>A pixel cat that remembers where you left off.</strong><br>
  A Mac menu bar timer with a coffee cup that fills as you work and a paw print for every 25 minutes.<br>
  <strong>让桌上的像素猫记住下一步。咖啡渐满，今天的专注也一枚枚留下爪印。</strong>
</p>

<p align="center">
  <strong><a href="https://github.com/Sealdot/focus-garden/releases/download/v3.4.2/FocusGarden-3.4.2-Mac.zip">Download for Mac · 下载</a></strong>
  · <a href="https://github.com/Sealdot/focus-garden/releases/tag/v3.4.2">What's new</a>
  · <a href="docs/focus-companion.md">中文使用指南</a>
  · <a href="#install-on-mac">Install</a>
  · <a href="#build-locally">Build from source</a>
</p>

<p align="center">3.4.2 · macOS 14+ · Apple silicon &amp; Intel · English &amp; 简体中文 · Works offline</p>

<p align="center">
  <a href="docs/screenshots/companion/app-icon-3.4.2.png">See the new Mac icon · 查看新旧图标对比</a>
</p>

<p align="center">
  <img src="docs/screenshots/companion/day-cycle.gif" width="720" alt="The same desktop cat at dawn, in daylight, at sunset and under the stars">
</p>

## Day &amp; night · 昼夜陪伴

Pink clouds drift past your first cup of coffee. By sunset, two birds fly over the cat. After 7 pm, stars twinkle beside a crescent moon. The sky follows your Mac’s local clock, with no location access or weather service. The colored backgrounds above illustrate different wallpapers. The cat stays on your own desktop.

**Paw menu → Style → Day & night** turns the sky on or off. It starts on and remembers your choice on this Mac. During focus, the sky moves at half speed. Low Power Mode and Reduce Motion keep the sky still.

晨云、晴昼、晚霞和星月随本机时间切换。点击状态栏爪印，进入[「装扮 → 昼夜动效」](docs/screenshots/companion/day-cycle-settings.png)即可关闭。你的壁纸、咖啡杯和爪印都保持原样。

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

**Privacy by default.** No account is required. App reminders, idle check-ins, website rules and on-device topic matching are all off by default. The optional website beta requests the front tab URL from Safari or Chrome during focus, matches your domains locally and keeps no browsing log. The optional language model compares your task with a work topic you supply. See the [3.4 guide](docs/focus-companion.md) for permissions and sync details.

## Install on Mac

1. Download the [Mac ZIP](https://github.com/Sealdot/focus-garden/releases/download/v3.4.2/FocusGarden-3.4.2-Mac.zip), unzip it and move **FocusGarden.app** to **Applications**. If upgrading, quit the previous version first.
2. Open **Focus Garden**. Look for the paw in the menu bar. The app runs without a Dock icon or a startup window.
3. Choose **Start** for 25 minutes or **Duration** for another length. You can work offline without an account or project setup.

This build is locally signed and has no Apple notarization. macOS may block the download from opening. You can [build the app locally](#build-locally) with Xcode. The release includes a [SHA-256 checksum](https://github.com/Sealdot/focus-garden/releases/download/v3.4.2/SHA256SUMS.txt).

## Daily paw prints

**See today’s progress.** The idle menu bar shows a paw and your saved time. A running timer takes priority. Choose **Desktop → Icon only when idle** to hide the total.

**Fill the mat together.** Every 25 minutes of saved focus earns a print, even across shorter sessions. The cat gets a cookie at 50 minutes, a cushion at 75 and a blanket at 100. Additional minutes keep counting. Select **Paw calendar** to revisit any day or view the week.

**Decorate the desk.** Choose a moss rug after 30 minutes of lifetime focus, a bookcase at 3 hours or a twilight theme at 6 hours. Combine any unlocked items in **Style**.

[Read about daily totals, milestones and the calendar](docs/daily-paws.md)

## Working in Studio

**One click from the menu to Studio.** Choosing **Open Studio** closes the menu and brings back the same window, including when it was minimized. The menu opens again on the next click.

**Focus and history.** Studio opens on **Focus**. Click the digits to change the timer and add a task if you like. **History** automatically records time spent, excluding pauses. End early and those minutes still count. Open any session to write a note or plan your next step.

| Focus | History |
| :---: | :---: |
| ![The compact Studio with a 25-minute timer and an optional task](docs/screenshots/focus.png) | ![Three sessions totaling 62 minutes, including an early stop](docs/screenshots/history.png) |

**Switch language as you work.** Select the globe in the menu or Studio for English, Simplified Chinese or the system language. Your timer keeps running and your own text stays as written. Use **More** in Studio for projects, the room, photos and sync.

[Read the workflow and verification notes](docs/studio-3.2.md)

## A focus block at a glance

| Ready | In progress | Paused | Saved |
| :---: | :---: | :---: | :---: |
| ![Start](docs/art/idle.png) | ![Half full](docs/art/half.png) | ![Pause mark](docs/art/paused.png) | ![Hot drink](docs/art/done.png) |
| Choose a duration | Tap the cup for your task | Keep your place | Rest or start again |

During a countdown, each quarter of active time fills another part of the cup. Finishing a full session saves a picture of the room. Choose a 1, 5 or 15 minute break when you are ready. Breaks never start another focus session automatically.

### Make the cat yours

<img src="docs/screenshots/style.png" align="right" width="252" alt="Style panel with the calico coat, mint cup, flower and a locked star">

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
| Click the cup to check time | Cup button or ⌘I |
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
python3 -m unittest discover -s Tests -p 'test_server*.py' -v
```

The Mac suite runs an isolated client, checks the clock and companion, drives native controls in both languages, times a real 30-second session and builds a universal release. See the [3.3 verification notes](docs/daily-paws.md#verification).

### Data and optional sync

The client saves sessions, notes, queued changes and original images locally. Pairing is optional. The development server uses Python and SQLite. For a local experiment, use this checkout's mock profile and a new named client library.

```sh
Scripts/studioctl validate --config Config/mock.json
Scripts/studioctl start --config Config/mock.json
Scripts/studioctl pair-code --config Config/mock.json
# After the experiment
Scripts/studioctl stop --config Config/mock.json
```

Open **Studio → More → Sync and library** and use the loopback address `http://127.0.0.1:8743` and the one-time code. Keep the service local. Keep pairing codes, data folders and backups private. The break and desktop appearance are local preferences. The existing iPhone and widget targets are included for continuity and are outside this Mac release’s validation scope.

## Design and validation

Read about the [3.4 focus companion](docs/focus-companion.md), [daily paw prints in 3.3](docs/daily-paws.md) and the [Studio workflow in 3.2](docs/studio-3.2.md). The following documents capture the earlier 3.1 research, design and verification baseline.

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
- [Shared](Shared) contains focus sessions, monotonic clock handling, local storage and optional sync.
- [Server](Server) and [Scripts](Scripts) contain the local service and administration tools.
- [System](System) and [Widget](Widget) contain existing Apple integration targets.
- [Tests](Tests) contains native acceptance checks, rendering tools and backend tests.

Issues are welcome with the OS version, build, reproduction steps and expected result. Use a clean trial library and remove private material from any attachments.
