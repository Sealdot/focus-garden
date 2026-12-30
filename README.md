<p align="center"><strong>English</strong> · <a href="README.zh-CN.md">简体中文</a></p>

<h1 align="center">Focus Garden</h1>

<p align="center">
  <strong>A pixel cat that keeps your place.</strong><br>
  Focus on one task, get a nudge when AI finishes, and come back to the next step you saved.
</p>

<p align="center">
  <a href="https://github.com/Sealdot/focus-garden/releases/download/v3.17.0/FocusGarden-3.17.0-Mac.zip"><strong>Download for Mac</strong></a> ·
  <a href="https://github.com/Sealdot/focus-garden/releases/download/windows-v1.14.0/FocusGarden-Windows-1.14.0-win-x64.zip"><strong>Windows 11 preview</strong></a> ·
  <a href="#installation">Installation</a> · <a href="docs/releases/v3.17.0.md">What’s new</a>
</p>

<p align="center">
  <a href="https://github.com/Sealdot/focus-garden/raw/refs/heads/main/docs/art/focus-garden-day.mp4">
    <picture>
      <source media="(prefers-reduced-motion: reduce)" srcset="docs/art/focus-garden-day.png">
      <img src="docs/art/focus-garden-day.gif" width="864" alt="Chestnut naps by the coffee cup while a writer drafts a newsletter. A photo task finishes, and the writer saves Add photo captions for the evening.">
    </picture>
  </a><br>
  <sub><a href="https://github.com/Sealdot/focus-garden/raw/refs/heads/main/docs/art/focus-garden-day.mp4">Watch the 20-second demo</a> · Illustrated with fictional tasks</sub>
</p>

## A day with Chestnut

**9:00 AM · Start writing.** Click the paw in your menu bar or system tray. Give yourself 25 minutes for the garden newsletter. Close the menu and watch the four marks on Chestnut’s saucer fill up as you work.

**9:10 AM · Let the photos take care of themselves.** While Codex resizes the photos, choose **Notify when done** for that task. Keep writing until Chestnut gives you a nudge. If you’re just waiting, use the separate wait timer. Those minutes stay out of your focus total.

**6:15 PM · Pick up where you left off.** At the end of a session, choose **Keep for later** and write “Add photo captions.” When you return, select the to-do to see that note. The timer waits for you to press Start.

## One to-do can take several sessions

On Mac, open **Paw → More → Open Studio → To-dos**. A quick thought from the menu bar is already here. Choose **Focus** beside a task to bring it into the timer.

<p align="center">
  <img src="docs/art/studio-317/todos-en.png" width="48%" alt="Studio shows the garden newsletter, its next step and 25 minutes of work across two sessions.">
  <img src="docs/art/studio-317/focus-en.png" width="48%" alt="The newsletter is selected on the Focus tab with Add photo captions ready for the next session."><br>
  <sub>Mac 3.17 · Studio views rendered with sample data</sub>
</p>

Finish a session and the to-do stays open. Click its title to revisit the original notes, or open **Paw calendar** to see how the week went. Checking off a to-do is a separate choice.

| When you want to… | On Mac |
| --- | --- |
| Capture a thought mid-session | Add a to-do from the paw menu. The clock keeps running. |
| Keep the desktop quiet | Hide Chestnut during calls or mute bubbles. Open the paw to catch up. |
| Follow a long AI task | Under **More → Alerts & chat → Task alerts**, choose what to follow. Approval requests always need your decision. |
| Give a build room to wait | Under **More → Computer care**, opt into scheduling for connected tools. The optional [WorkGate guide](docs/workgate-en.md) explains what it can run. |

**Offline by default for focus work.** The timer, to-dos and notes need no account. On Mac, to-dos stay in the current local library. You choose whether to copy a to-do title into a session record. Task alerts are optional. Mac supports Codex and Devin Local. The Windows preview supports local Codex and scripts.

## Installation

### Install on Mac

[Mac 3.17.0 (38)](https://github.com/Sealdot/focus-garden/releases/download/v3.17.0/FocusGarden-3.17.0-Mac.zip) · macOS 14 or later · Apple silicon and Intel · [SHA-256](https://github.com/Sealdot/focus-garden/releases/download/v3.17.0/SHA256SUMS.txt)

Back up your library and quit the old version. Unzip the download, move **FocusGarden.app** to **Applications**, then launch it. Look for the paw in the menu bar. There’s no Dock icon. Use the globe in Studio to switch between English and Simplified Chinese.

The Mac build is signed locally without Apple notarization. If macOS blocks it, you can [build from source](#build-locally). The public app and the separate local preview use different libraries.

### Install on Windows

[Windows 1.14.0 preview](https://github.com/Sealdot/focus-garden/releases/download/windows-v1.14.0/FocusGarden-Windows-1.14.0-win-x64.zip) · Windows 11 x64 · [SHA-256](https://github.com/Sealdot/focus-garden/releases/download/windows-v1.14.0/SHA256SUMS.txt) · [Windows guide](Windows/README.md)

Extract the entire ZIP to a new writable folder. Run **FocusGarden.Windows.exe** and look for the paw in the system tray. This preview is unsigned. When upgrading, quit the old app, back up **Data** and copy it beside the new executable before starting.

[Feature guides and earlier interface examples](docs/feature-tour.md) · [Windows verification](Windows/STATUS.md)

## Build locally

For Windows, follow the [Windows build and test guide](Windows/README.md). The steps below build the Mac app.

The [Mac and iPhone design guide](docs/design-system.md) lists the shared type, color and control rules. Run `python3 Tests/design_contract.py` to check them before rendering the native views.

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

[iPhone guide in Chinese](docs/phone-focus.md) · The iPhone client is available as a development build.

**Mac 3.17.0 and the iPhone 3.2.0 development build** support direct pairing on the same trusted network. Choose **Paw menu → More → Connect iPhone**, then enter the six digits in **Connect Mac** on iPhone. You can choose your own code on the Mac. The phone keeps its previous local library separate. See [the pairing guide in Chinese](docs/nearby-sync.md) for access, reconnection and data handling. Run `Tests/check_nearby.sh` to check this path using two isolated stores on a Mac.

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
