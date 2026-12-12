# Mac 3.1 verification plan

[Overview](../README.md) · [Research](research.md) · [Product](product.md) · [Interaction](interaction.md) · [Stories](stories.md)

The cases below are acceptance conditions. See the [run report](verification.md) for execution status, evidence and exclusions. A manual case is open until observed on a physical desktop.

## Repeatable setup

Use macOS 14 or newer with full Xcode, the selected developer tools and Python 3. From the checkout run the following commands. Each Mac run uses a new test profile and records the artifact directory in its first output line. Use a fresh checkout or clean build directory to rule out stale objects. No pairing or production endpoints are required.

```sh
Tests/check_mac.sh
python3 -m unittest discover -s Tests -p 'test_server*.py' -v
```

The Mac script builds the Acceptance target, runs isolated stores and hidden AppKit panels, then builds the universal Release and checks both architectures and its signature. Keep logs and example JSON local. For comparison, record OS, architecture, build, test ID, input state, action, observed result, timestamp and whether a clock was injected. Never include real notes or credentials with a bug report.

## Automated cases

| ID · priority | Initial condition and action | Expected observation | Test entry |
| --- | --- | --- | --- |
| A01 · P0 | Create two defaults suites, set name, coat, cup and charm in the first, reconstruct both, clear the override. | First restores the choices. Second stays at its defaults. Blank restores the fallback. | [Preferences](../Tests/brew_acceptance.swift) |
| A02 · P0 | Check each selected charm at one second below, at and one above 1, 1,500 and 7,200 seconds. | Unavailable below, selected at and above. Three cup choices and four accessory states draw distinctly. | [Eligibility and artwork](../Tests/brew_acceptance.swift) |
| A03 · P0 | Start free focus from an empty offline library. Run a second fixture with a 30-second trial. | Exactly one active round and an everyday project. No prior pairing required. | [Companion](../Tests/companion30_acceptance.swift), [trial](../Tests/brew_acceptance.swift) |
| A04 · P0 | For a 30-second trial advance to 7.25, 7.5, 15 and 22.5 active seconds. Include a stale rest reading. | Levels 0, 1, 2, 3 respectively. Focus wins. | [Progress](../Tests/brew_acceptance.swift) |
| A05 · P0 | Pause at 7.5 seconds, wait 120 seconds, resume. | One quarter and 23 seconds left throughout pause. Next threshold after 7.5 more active seconds. | [Progress](../Tests/brew_acceptance.swift) |
| A06 · P0 | Reach zero without settling. Commit, inspect at six seconds after the response, then request rest. | Level 3 while pending, 4 on success, 0 after feedback, 4 during rest. | [Progress](../Tests/brew_acceptance.swift) |
| A07 · P0 | Finish another session at 20 of 30 seconds and reinsert the prior completed record. Separately annotate before early finish. | Empty cup. 50 total seconds and one completion. Existing note retained, no early reward. | [Replay](../Tests/brew_acceptance.swift), [early finish](../Tests/companion30_acceptance.swift) |
| A08 · P0 | Reopen past a deadline and settle twice. Load an old library and check growth on both sides of each threshold. | One capped result. No second settlement. Old records contribute once. Pre-upgrade copy retained. | [Recovery](../Tests/companion30_acceptance.swift) |
| A09 · P1 | Render all five levels and compare PNG data. Test cat, cup, hollow handle, label area and hot steam at 0.5, 1.6, 2.3 and 3 times scale. | Levels differ. Opaque regions map to the intended target, holes pass through and changing the art invalidates the mask. | [Drawing](../Tests/brew_acceptance.swift) |
| A10 · P0 | While paused, request two peeks, render, wait for disappearance and compare the session file. | A visible label in the preview expires. No new window, changed countdown or saved bytes. | [Menu](../Tests/menu_render.swift) |
| A11 · P0 | Create a hidden panel, move to a known rectangle, recreate in-process and in a second process. | Transparent, non-key and non-main. Position and size match, stored work unaffected. | [Panel](../Tests/companion_window.swift) |
| A12 · P0 | Start 1, 5 and 15 minute rests. Try invalid values, overlap and a start during running or paused focus. Skip twice. | Only supported lengths succeed. No extension, no overlap, no idle ticker after skip. | [Rest](../Tests/break_acceptance.swift) |
| A13 · P0 | Restore a rest with 0.125 s remaining, at deadline, after a long gap, with clock regression and with corrupt bytes. Start 900 s in one process and advance 700 s before the next. | One second displayed before expiry. Expired, invalid and future starts clear. 200 seconds remain across the process boundary. | [Rest](../Tests/break_acceptance.swift), [relaunch](../Tests/companion_window.swift) |
| A14 · P0 | Compare file, growth and rewards before and after rest. Inject an incoming active snapshot or start locally. | No credit or pending operation from rest. Active work cancels rest and its ticker. | [Precedence](../Tests/break_acceptance.swift) |
| A15 · P0 | Roll wall time in both directions, reopen paused, simulate missed ticks and a new boot with calibration. | Same-boot work follows monotonic time. Pauses excluded. Unknown time handled by the existing calibration path. | [Clock](../Tests/clock_acceptance.swift) |
| A16 · P0 | Save a scene and progress, reopen and check the original. Render wardrobe and rest against a saved fixture. | Original available, journal intact, stored session file byte-identical after display changes. | [Features](../Tests/feature_acceptance.swift), [menu](../Tests/menu_render.swift) |
| A17 · P0 | Use a directory blocked by a regular file, then attempt to start. | Storage reports failure. No false success. See A22 for the deadline failure path. | [Storage](../Tests/companion30_acceptance.swift) |
| A18 · P1 | Render idle, active, paused, peek, completion, break and both wardrobe appearances. | Eight distinct images at 348 pt wide within the height limit. Inspect text and control contrast visually. | [Render](../Tests/menu_render.swift) |
| A19 · P0 | Run both Python suites against temporary files and loopback services. Include concurrent finish, duplicate operation, lost reply, backup and rollback. | All service checks pass, including refusal to discard new writes. | [Protocol](../Tests/test_server.py), [reliability](../Tests/test_server_v2.py) |
| A20 · P0 | Build the ordinary Release. Check architectures, version and signature after packaging. | 3.1.0 (5), arm64 and x86_64 present, signature valid on disk. Signing is ad hoc. | [Build](../Tests/check_mac.sh) |
| A21 · P0 | Let an isolated 30-second session run on the actual clock. Keep the menu closed and allow the scheduler to settle. | One completed session, 30 credited seconds, one reward, no duplicate at second settlement. | [Real-time check](../Tests/menu_render.swift) |
| A22 · P0 | Replace the JSON destination with an empty directory during finish and again during a start on break. Restore and retry. Select a different project for the new round. | Failed finish holds 3/4 with no reward. One retry succeeds once. Failed start preserves rest. Successful repeat keeps only duration, protects the original photo hash and uses the selected project. | [Write recovery](../Tests/menu_render.swift) |

## Physical desktop and exploratory cases

Run the ordinary Release with a **new named profile** and an expendable document. Keep an independent record of focus ownership and underlying clicks. These checks require an interactive desktop. No evidence from an older build counts toward them.

| ID · priority | Setup and action | Pass condition |
| --- | --- | --- |
| M01 · P0 | Start from a blank profile with a text editor in front. Check the first launch while the network is unavailable. | The pet and paw appear. No mandatory studio, pairing, input monitoring or unexpected activation. |
| M02 · P0 | Start 30 seconds from the paw, then run 25 minutes from the cat menu. Dismiss both menus while running. | Both advance and settle once. No second window or unexpected focus start. |
| M03 · P0 | Type in an editor. Click the cat, cup, handle opening, label and adjacent editor button. Sweep quickly and repeat while dragging. Try the local shortcuts from home and outside it. | Text entry remains with the editor during desktop taps. The correct action occurs once. No editor shortcut is intercepted outside the panel. |
| M04 · P0 | Start each rest length from the available entry points. Skip, expire, start focus directly and start from the studio. | Correct rest marker. All start paths favor actual focus. No phantom work, missed skip or auto-start. |
| M05 · P1 | Set twelve characters including emoji, attempt a thirteenth, clear and reset. Try every coat, cup and eligible charm. Relaunch both named profiles. | Correct limit, preview, readability and persistence. Locked item never equips. Reset preserves growth. |
| M06 · P0 | Move at 50% and 200%, pinch, unplug a monitor, enter full screen, return, hide and enable whole-pet pass-through. | Panel reachable, application unobstructed in full screen, position recovered, both preferences reversible from the paw. |
| M07 · P1 | Finish 50 min on project A with a note. Select B, use repeat. Stop early and inspect home again. | New ID in B, 50 minutes with no copied task. Early result reported accurately and no repeat of the partial duration. |
| M08 · P0 | Keep an original photo digest. Change desktop name and coat, switch project, reconnect after offline use, reopen the journal. | Identical old photo and note, correct destination and one record per ID. No desktop style pushed into the project. |
| M09 · P1 | Enable VoiceOver, keyboard navigation, Reduce Motion and dark mode. Navigate the wardrobe and reach every timing action. | Readable phase, status, time and lock labels. No dependence on color or looping motion. No focus trap. |
| M10 · P0 | In a disposable test fixture deny local save at the deadline. Observe the pending state, restore access, retry and reopen. | No premature full cup or duplicate. Exactly one committed result after successful retry. |
| M11 · P0 | On a dedicated test Mac, sleep across a running deadline, a paused interval and an active break separately. Wake, reopen and compare IDs. | Credited time capped once. Paused duration unchanged. Expired rest dismissed. No fabricated session. |
| M12 · P1 | On matched hardware compare 3.0 and 3.1 over a two-hour work period. Alternate visible, hidden, resting and reduced motion. Sample CPU, footprint and wakeups. | No growing idle timer count or retained panel per transition. Investigate sustained regressions above 20% against the matched baseline before wider rollout. |

P0 means an integrity or core-use failure blocks a stable release. P1 means a usability or efficiency issue to evaluate before wider rollout. The source preview can expose the automated results and the outstanding physical checks separately.
