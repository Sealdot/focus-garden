# Daily paw prints · Focus Garden 3.3 for Mac

Open the paw in the menu bar to see today’s progress. When the timer is idle, click the cup on the desktop to check your saved time and print count. While focusing, the cup and menu bar still show the current session. Use **Desktop → Icon only when idle** to leave more room in the menu bar.

## How a day unfolds

| Saved time today | What stays on the desktop |
| --- | --- |
| 5 minutes | A faint print on the mat |
| 25 minutes | The first full print |
| 50 minutes | A second print and a cookie |
| 75 minutes | A third print and a cushion |
| 100 minutes | A blanket and four golden prints |
| Beyond 100 minutes | The blanket stays. The menu and calendar count additional prints. |

A brief greeting marks the first start of the day. A saved session gets a short response, even when you stop early. A new day starts with a fresh mat. There are no missed-day penalties or automatic restarts.

For example, 19 minutes 58 seconds followed by another 7 minutes 3 seconds earns one print. The menu shows 27 minutes and rounds the time to the next print up to 23 minutes. The underlying record keeps all 1,621 seconds.

## Paw calendar

Select **Paw calendar** in the menu or Studio and choose a day. A dot means there is saved time under 25 minutes. Each task opens its existing record. Select a day in the weekly chart to change the detail view. Weeks run Monday through Sunday, and the weekly print count adds up the prints earned each day.

The calendar reconstructs the mat, keepsakes and plant from saved time. It uses your current appearance choices where eligible. Original session photos remain untouched. Early finishes contribute time but do not create completion photos.

Dates use the Mac’s local time zone. A session that crosses midnight contributes its actual working seconds to each day, excluding pauses. A time zone change can move work between dates. Breaks, running timers and failed saves add nothing. Duplicate session IDs count once. The totals are computed on this Mac without a new server schema or tracking service.

## Lifetime unlocks

<img src="screenshots/paw-desk.png" width="290" alt="Style panel with the moss rug, bookcase and twilight theme enabled">

Open **Style** to mix the moss rug (30 minutes), bookcase (3 hours) and twilight theme (6 hours). Existing sessions count. Resetting your style removes the selected items while keeping your saved time and unlocks. Your desktop choices stay local to the profile.

## Verification

The Mac test suite drives native, offscreen AppKit and SwiftUI controls against isolated libraries. It checks first use, early saves, status text and icon preference, pause and break priority, midnight rollover, local time zones, daylight saving time, duplicate records, all daily stages, decor selection, calendar navigation and opening the correct task. The suite also exercises atomic write failure and retry, a real 30-second timer, and both architecture slices of the locally signed Release.

The screenshots use synthetic sessions. The test machine uses Apple silicon. Intel execution, older macOS versions, a full VoiceOver walkthrough and the effect on real-world focus habits remain untested. The Mac release leaves the iPhone and widget workflows unchanged.
