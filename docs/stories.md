# User story map

[Overview](../README.md) · [Research](research.md) · [Requirements](product.md) · [Interaction](interaction.md) · [Tests](tests.md)

Read across for one working day. Read down for additional needs at a given moment. The first two rows and recovery belong to the Mac release. The final row is a research backlog.

| Slice | Arrive | Choose | Start | Stay focused | Finish | Recover and return |
| --- | --- | --- | --- | --- | --- | --- |
| First round | S01 Find the paw | S02 Pick a cup | S03 Try 30 seconds | S04 Read the cup | S05 See the receipt | S06 Take a short break |
| Regular use | S07 Restore my corner | S08 Wear a keepsake | S09 Repeat a duration | S10 Pause for a call | S11 Stop early | S12 Reopen the journal |
| Access and interruptions | S13 Reach a hidden pet | S14 Reset my style | S15 Prevent overlap | S16 Work by keyboard | S17 Retry a save | S18 Reopen after absence |
| Explore later | Optional first-tip | Project cup palettes | Custom menu preset | Larger visible saucer | Optional reflection | Long-rest suggestions |

## Stories and acceptance

| Story | Need and reason | Given, when, then | Requirement · test |
| --- | --- | --- | --- |
| S01 | As a first-time user I want to stay in my editor. | With a clean profile, launch the app. A paw and pet are available without opening a studio form or requesting input access. | R1, R8 · M01 |
| S02 | As a reader I want a cat that is mine. | Before the first session, set a nickname, coat and cup. The preview changes, and a relaunch of that profile keeps the choices. | R6 · A01, A02, M05 |
| S03 | As a skeptical visitor I want to try the whole loop quickly. | With no project, choose 30 seconds. A single session starts and no setup blocks it. | R1 · A03, M02 |
| S04 | As a writer I want a time check without leaving my sentence. | During work, compare two levels and tap the cup. The label disappears on its own. Focus and saved work remain unchanged. | R2, R3 · A04, A05, A10, M03 |
| S05 | As a finisher I want to know my work was saved. | When due, the cup does not fill until the write succeeds. One eligible scene and one record survive replay. | R2, R4 · A06, A07, A08 |
| S06 | As a reader I want a break without another demand. | Start a break, let it expire or skip it. Return to idle with no additional work, photo or automatic restart. | R5 · A12–A14, M04 |
| S07 | As a multi-display user I want the cat out of the way. | Drag and resize, reopen, then disconnect the display. The position is retained when valid or reclaimed onto a visible screen. | R8 · A11, M06 |
| S08 | As a returning owner I want to recognize a milestone. | Open the wardrobe before and after each threshold. An earned item becomes selectable. The choice leaves the scene file intact. | R6, R7 · A02, A09, A16 |
| S09 | As a developer I want another block of the same length. | After a completed custom block, change the selected project and repeat. The new free round keeps the duration and starts under the displayed project. | R1, R9 · A22, M07 |
| S10 | As a worker on call I need time away to be excluded. | Pause halfway. Wait, reopen and resume. Neither cup nor credited time advances during the gap. | R2 · A05, A15 |
| S11 | As an interrupted worker I want credit for the time I had. | End before zero. Whole active seconds and previous notes remain. No completion photo is issued. | R4, R7 · A07, A08 |
| S12 | As a project owner I want to recall the work behind a photo. | Reopen the studio, find the project, open its note and compare the original scene after changing the desktop appearance. | R6, R9 · A16, M08 |
| S13 | As a presenter I want to hide the cat and get it back. | Hide or enable pass-through. Use the paw to undo both independently. Work continues. | R8 · M06 |
| S14 | As someone sharing a Mac I need a clean local appearance. | Restore defaults in one profile. History and unlocks remain, and another named profile keeps its own choices. | R6, R7 · A01, M05 |
| S15 | As a user of more than one entry point I want one clock. | During a break start work from the studio. The break stops. Requests for another break while running or paused are ignored. | R5 · A12, A14, M04 |
| S16 | As a keyboard-first user I want an explicit interaction. | On menu home invoke pet or peek. In a document use the same keys. Only the menu commands should act on the cat. | R3, R8 · M03, M09 |
| S17 | As someone low on disk space I want honest status. | Force a save failure in a disposable profile, restore write access and retry. There is no premature success and only one final record. | R4 · A06, A17, A22, M10 |
| S18 | As a laptop user I need the correct state after returning. | Relaunch after a focus or rest deadline. The first is capped and settled once. The second is dismissed. Physical sleep is verified separately. | R4, R5 · A13, A15, M11 |

**Dependency order.** The local session and its clock supply S03–S05 and S10–S11. Their saved totals support S08 without new reward writes. The local rest timer supports S06 and S15 independently of the sync service. The menu remains available before S13 can be enabled. Each visible cue needs a text equivalent for S16.

**Release interpretation.** A story can have both automated and manual cases. Passing a model test does not close the physical desktop portion. See the [verification matrix](tests.md) for what was actually exercised.
