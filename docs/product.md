# Product specification · Brew Together

[Overview](../README.md) · [Research](research.md) · [Interaction](interaction.md) · [Story map](stories.md) · [Tests](tests.md)

**Mac 3.1.0, build 5** · A quiet desktop companion for people who read, write and code in another app. The central promise is that the cat can tell you how far you have come, keep a record of interrupted work and give you a reason to look away at the end.

## The problem in 3.0

Someone who was halfway through a chapter could see a working cat, a menu clock and a plant. The cat gave little information about **this** round until its final stretch. The mug was decorative. A break had no separate clock. The studio kept project scenes, but changing how the cat looked on a single Mac was not part of starting work.

Three different time scales now have different objects. The **cup** reflects one round. A **charm** marks an early milestone the owner can wear. The **plant** continues to represent long-term effort. The journal answers what actually changed in the project.

## Walking through one morning

Mina chooses a mint cup and leaves her project alone. She starts 25 minutes from the paw in the menu bar. At 12:30 of actual focus the cup is half full. She pauses for a call. Eight minutes later it is still half full. She resumes and finishes. The cat gets a hot drink, the journal gets one scene and a flower becomes available. She can select the flower, take five minutes or walk away. Nothing needs to be collected before leaving.

Later she starts 50 minutes and stops after seven. The ledger now contains 32 minutes of effort, one photo and an early record. The next day her desktop cat is still wearing the flower. The original project photo still shows the original scene.

## Requirements and release boundaries

| ID | Priority | Rule | Observable acceptance |
| --- | --- | --- | --- |
| R1 | P0 | Keep a 25-minute start visible from idle. Offer 50, 5, 1 minute and 30 seconds as alternatives. Repeat uses the last completed round's duration when that is the latest record. | One active ID. Free focus uses the selected project or creates the everyday project. No copied task, tag or note. No repeat shortcut for an early record. |
| R2 | P0 | Show an empty cup, then a quarter, half and three quarters at 25%, 50% and 75% of credited elapsed time. Preserve the level on pause. | A late wake-up does not add overtime. At zero before save the level stays at three. A saved completion gives the short full-cup response. |
| R3 | P0 | Tapping the cup peeks at the clock. Tapping the cat gives affection. Dragging moves the panel. Offer explicit keyboard equivalents on menu home. | No interaction changes the timer, creates a record or awards credit. Transparent areas and whole-pet pass-through remain available. |
| R4 | P0 | Save locally before celebrating. Completion may create a scene photo. Early finish retains whole real seconds and the existing note. | A failed write shows a retry path. Reopening, a duplicate receipt or a late callback cannot earn the session twice. |
| R5 | P0 | Offer manual 1, 5 and 15 minute breaks outside active sessions. Keep the break on this Mac. | Time is visible in the menu. Expiry or skip returns to idle. Starting focus wins over rest. There is no automatic restart, photo or growth during rest. |
| R6 | P0 | Let the owner set a local nickname, choose a coat and cup, equip one available charm and reset the choices. | Preview updates immediately. Choices survive reopening the same local profile. Reset preserves time, eligibility, projects, photos and window geometry. |
| R7 | P0 | Reuse the existing ledger for unlocks. Show the required and remaining time for locked choices. | Old qualifying work counts. No collection deadline, decay, currency, streak loss or penalty for stopping. |
| R8 | P0 | Remain usable when hidden, click-through or motion-reduced. Keep project settings, journal and optional sync in the studio. | The menu stays reachable and can reverse hiding and click-through. Timing remains independent of animations. |
| R9 | P1 | Make current work and history understandable in a compact panel. | Show project before start, current task during work, the last outcome when idle, and a local save or sync status. |

### Growth and display rules

| Object | Source of truth | Thresholds | Effect of switching or resetting |
| --- | --- | --- | --- |
| Cup | Active session elapsed time, local break or recent saved response | 0/4 through 3/4 active, 4/4 after completion or during a break | Color is cosmetic. Changing it cannot restart the round. |
| Charm | Saved completed and early work in the current library, deduplicated by session ID | None from the start, scarf at 1 second, flower at 1,500 seconds, star at 7,200 seconds | Selection is voluntary. An ineligible saved choice renders as none. A reset unequips the item. |
| Plant | The same cumulative time | Sprout at 1 second. Further stages at 1, 4, 12, 30 and 60 hours | Existing growth stages are retained. |
| Photo | The project's captured scene and a completed session | One per eligible completed session | Local name, coat, cup and charm do not rewrite project history. |

The early thresholds let a short trial demonstrate ownership, one standard round yield a visible choice and several rounds reward a return. They are design decisions to evaluate. Existing work can unlock every item on day one. A person with 1,499 saved seconds who stops early after one more second receives the flower without receiving a completed photo for that partial round.

### Failure, privacy and maintenance

The local focus store remains authoritative for the desktop. A pending remote acknowledgement is distinct from a failed local write. Existing conflict handling stays in the studio. A valid named profile selects its own preferences and files. Breaks and desktop style do not add records to the sync protocol. Existing time-since-input sensing can choose an idle pose. The new interactions add no key logging, microphone, account, tracking SDK or global shortcut registration.

The Mac build changes independently of iPhone and widget behavior. There is no store, subscription, multiplayer feature, input leaderboard, forced lockout or automatic work loop in this release. Use a fresh named profile during evaluation. To step back, quit the trial and reopen the previous build with its original profile. Keep any new trial data if it matters. Do not replace a populated library with a test copy.

## What would make this worth keeping?

Measure with consent using the [study protocol](research.md). First-start success is the number of unassisted starts in ten seconds divided by attempts. Glance accuracy is the share of participants who rank both early and late frames correctly. Voluntary return means a new intentional start on a later study day. Compare visible-use days, false clicks and missed breaks within each participant. Separately check lost focus, duplicate credit, lost notes and changes to historical photos. Any such integrity regression takes priority over engagement. These are proposed measures. The build does not transmit analytics.

Follow-up candidates are a user-chosen longer rest after a set of rounds, a saucer that is easier to target on very small screens and optional project-specific cup colors. Choose among them from observed missed transitions and mistakes. Revisit a paid visual pack only if people can already use the timer and explain why they would keep the companion.
