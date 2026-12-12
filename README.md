<p align="center">
  <img src="docs/art/smoke.png" width="264" alt="A gray pixel cat wearing a flower, beside a mint coffee cup and a sprout">
</p>

# Focus Garden

A quiet Pomodoro companion for macOS. A pixel cat settles next to your work, a cup fills as you focus, and a plant grows from the time you actually spent.

**Mac 3.1.0 · Brew Together** &nbsp; | &nbsp; macOS 14+ &nbsp; | &nbsp; Apple silicon & Intel &nbsp; | &nbsp; SwiftUI + AppKit

[Try the preview](https://github.com/Sealdot/focus-garden/releases/tag/v3.1.0-preview.1) · [Build locally](#build-locally) · [Design notes](#design-and-validation) · [What was tested](docs/verification.md)

> The app interface is in Simplified Chinese. This guide, the product documents and the release notes are in English. This is a source preview with a locally signed Mac build. Hardware and live desktop checks are still open.

## A focus block at a glance

| Ready | In progress | Paused | Saved |
| :---: | :---: | :---: | :---: |
| ![Start](docs/art/idle.png) | ![Half full](docs/art/half.png) | ![Pause mark](docs/art/paused.png) | ![Hot drink](docs/art/done.png) |
| Choose a duration | Tap the cup for time | Keep your place | Rest or start again |

1. **Start from the paw.** Use the green button for 25 minutes or its adjacent menu for 50, 5 or 1 minute, or a 30-second trial. No account, project setup or server is required.
2. **Stay in your editor.** Each quarter of active time adds a mark. Click the cup to reveal the remaining time for three seconds. Click the cat for a heart. Drag to move, pinch to resize or right-click for controls.
3. **Take a break on your terms.** A saved completion makes a hot drink and a project scene. Choose 1, 5 or 15 minutes of rest. Skip it or start working again directly. Rest adds no focus credit and never starts work automatically.
4. **Come back to your work.** Early stops keep real effort and existing notes. Open the studio from the bottom of the menu to revisit projects, notes and photos.

### Make the cat yours

Use the shirt button to change the desktop nickname, coat, cup and accessory. These choices stay in the local profile. A saved project photo keeps its original look.

| Scarf · first saved second | Flower · 25 minutes | Star · 2 hours |
| :---: | :---: | :---: |
| ![Honey cat with a red scarf](docs/art/scarf.png) | ![Smoke cat with a flower](docs/art/smoke.png) | ![Calico cat with a star](docs/art/calico.png) |

Work carries over across days, including early finishes. There is no streak to protect. You can read quietly and earn the same progress as someone typing.

### Controls

| While using the desktop | In the open paw menu |
| --- | --- |
| Click the cat to pet it | Heart button or ⌘P |
| Click the cup to check time | Cup button or ⌘I |
| Right-click to hide or enable click-through | Use the desktop menu to show the pet or turn off click-through |
| Drag the artwork or pinch to scale | Choose a size between 50% and 200% |
| Work or rest with the menu closed | Pause, resume, stop early, skip rest or repeat a duration |

The keyboard commands belong to the home panel. The app reads elapsed time since input for its idle pose. It does not need the contents of your keystrokes. There is no requirement to install a keyboard monitor.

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

The Mac suite builds an isolated Acceptance client, runs the clock and companion checks, renders the native menus offscreen, exercises a real 30-second session and builds a universal Release. See the [test matrix](docs/tests.md) for manual scenarios and [run report](docs/verification.md) for coverage.

### Data and optional sync

The client saves sessions, notes, queued changes and original images locally. Pairing is optional. The development server uses Python and SQLite. For a local experiment, use this checkout's mock profile and a new named client library.

```sh
Scripts/studioctl validate --config Config/mock.json
Scripts/studioctl start --config Config/mock.json
Scripts/studioctl pair-code --config Config/mock.json
# After the experiment
Scripts/studioctl stop --config Config/mock.json
```

Open the studio's sync settings and use the loopback address `http://127.0.0.1:8743` and the one-time code. Keep the service local. Keep pairing codes, data folders and backups private. The break and desktop appearance are local preferences. The existing iPhone and widget targets are included for continuity and are outside this Mac preview's validation scope.

## Design and validation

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
