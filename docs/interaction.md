# Interaction design · Mac 3.1

[Overview](../README.md) · [Research](research.md) · [Product](product.md) · [Story map](stories.md) · [Tests](tests.md)

The desktop stays in the background. The cat offers a coarse reading, the cup gives a precise one and the paw menu holds actions. The text below uses English descriptions for the Chinese controls in this build.

| Before work | Halfway | Saved | Rest |
| :---: | :---: | :---: | :---: |
| ![Empty cup](art/idle.png) | ![Two marks](art/half.png) | ![Hot cup](art/done.png) | ![Resting beside a full cup](art/break.png) |
| Pick a duration | Tap for time | Photo saved | No focus credit |

## Navigation

```mermaid
stateDiagram-v2
    [*] --> Ready
    Ready --> Focus: Start or repeat duration
    Focus --> Paused: Pause
    Paused --> Focus: Resume
    Focus --> Pending: Deadline
    Pending --> Pending: Save error or retry
    Pending --> Saved: Local commit
    Focus --> Early: Stop before zero and save
    Paused --> Early: Stop and save
    Saved --> Ready: Feedback expires
    Early --> Ready: Feedback expires
    Ready --> Break: Choose rest
    Saved --> Break: Choose rest
    Early --> Break: Choose rest
    Saved --> Focus: Start again
    Early --> Focus: Start
    Break --> Ready: Skip or expire
    Break --> Focus: Successful new start
```

The wardrobe and studio are views over these states. Neither suspends the clock. Dismissing the menu leaves work or rest running. A new active session takes precedence over a stale break. A saved response is temporary and never prevents starting again.

## Surfaces and control order

| Surface | Structure | Behavior and exit |
| --- | --- | --- |
| Desktop | Transparent 125 × 72 point design grid, default scale 1.6. Plant at left, cup and saucer in the middle, cat at right. | Float without taking key status. The desktop yields to full-screen spaces. The context menu offers timing, interaction, display, studio and quit actions. |
| Menu bar | Paw when idle, remaining time during work, pause mark while paused, rest marker and remaining time on break. | Open to see details. Reach this even when the pet is hidden or ignores the pointer. |
| Home · 348 pt | Name, cumulative time and photos, wardrobe entry. State and pet preview, primary command, secondary commands. Pet, peek and desktop menu. Studio, quit and persistence status. | Default 25 minutes stays visible when idle. Other durations start immediately. A completed nonstandard round has a separate repeat command. The target project is shown before work. A new milestone replaces the cup hint with a wardrobe shortcut to the highest newly available item. |
| Working | Phase and cup fraction, digits, task or free focus, pause/resume and early finish. | At zero remove pause and show saving or retry. Closing the menu does not cancel settlement. |
| Break | Break label and clock, reminder to restart manually, start controls, skip. | Default is five minutes. The adjacent picker and cat menu offer 1, 5 or 15 minutes. No break option during work, including pause. |
| Wardrobe | Back, title, restore defaults, live preview, nickname, coat, cup and four accessory rows. | Changes apply immediately. Back returns home. Blank name uses the original name. Reset clears desktop overrides. Time, placement and history remain. |
| Studio | Existing workspace, projects, notes, photos and connection settings. | Open explicitly for history and project changes. Return to the desktop by closing the studio. |

## Input contract

| Input | Immediate result | Conflict handling |
| --- | --- | --- |
| Click cup or saucer | A three-second label reports idle, work, pause, waiting to save, completion, early finish or rest. | A second peek renews the interval. The label adds no hit area. The active clock remains authoritative. |
| Click cat, plant or rug | A brief heart response. | Acknowledgement can cover the pose for four seconds. Cup level and time continue to reflect the session. |
| Drag visible artwork | Move after at least four points of displacement. Save position on release. | Crossing the threshold latches a drag even on returning to the start. A transparent pixel follows the pass-through mask. |
| Secondary click | Open timing actions and display preferences. | The clock continues to be calculated from timestamps. Revalidate work state when handling the command. |
| Pinch or pick size | Resize around the lower center. Presets include 50, 75, 100, 150 and 200 percent. | Constrain continuous scale to 0.5–3. Reclaim the panel after display changes. |
| Menu home ⌘P / ⌘I | Pet / peek. Both also have labeled buttons. | These are local SwiftUI commands. Editing the name and typing in another application must remain independent. |
| Hide or pass through | Hide the panel or let underlying apps receive all clicks. | Reverse from the paw menu's desktop controls. The two preferences are independent. |

## Visual and timing rules

- Use warm paper, dark green ink, one filled primary action and a quieter secondary action. Dark appearance reverses foreground contrast. Digits use equal widths. Text and symbols carry state without relying on cup color.
- In a 25-minute session the three steps occur at **06:15, 12:30 and 18:45 elapsed**. In a 30-second trial they occur at 7.5, 15 and 22.5 seconds. Remaining seconds round upward. Rendering cadence can delay a visible transition until the next refresh.
- A low loaf is the ordinary working pose. The cat becomes alert for the final 10% or 30 seconds, whichever is longer. A 30-second trial therefore starts alert. Pause adds a two-bar cue. A successful finish gives six seconds of full-cup feedback. Starting rest keeps a hot cup visible. Early finish shows a brief acknowledgement with an empty cup.
- Choose the inherited coat or honey, smoke or calico. Pick clay, mint or midnight. Accessory rows show a lock with the remaining investment, an available choice or a checkmark. A nickname accepts up to twelve characters. Whitespace falls back to the original name.
- Respect Reduce Motion and the studio motion setting. Static frames still communicate fill, pause and selection. The screen reader label includes the companion and phase, with cup color, charm and percentage as its value. The hidden panel is never the only place to control a timer.

## Recovery paths

If saving fails, retain the active session and expose the status in the menu. At zero the cup stays below full. A later successful retry can create the response once. Offline work can be locally complete with sync still pending. Resolve conflicts through the studio. Reopening uses the existing focus clock rules and the separate local break deadline. Reaching the end of a break while away never starts a new session.

The panel samples pointer position at intervals while visible and interactive. Test very fast cursor crossings on a real desktop as well as the static mask. Offscreen rendering alone cannot prove delivery of a click to another process.
