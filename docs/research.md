# Can a cat make a timer easier to read?

[Overview](../README.md) · [Product decisions](product.md) · [Interaction](interaction.md) · [Story map](stories.md) · [Verification](tests.md)

**Decision for Mac 3.1** — Show progress on an object beside the cat. Let a person ask for a precise reading without opening the studio. Reserve the strongest response for saved work and leave the next timer up to them.

## Scope and method

The question was whether the companion could help someone **start, judge progress and step away** without adding work to care for it. We compared the same tasks across first-party listings, developer pages and public project documentation on 12 December 2026. The sample emphasizes paid coffee and cat products, with lower-cost timers and a typing companion as controls. Mac tools carry more weight for window behavior. Games inform motivation. Phone features inform personalization only.

The following are documented behaviors. We did not buy or run competitors, interview their users, measure their resource usage, or infer conversion from ratings. Dollar amounts are examples seen on the linked pages, subject to region, sale and date. The design implications in the last column are our hypotheses. No artwork or code was imported.

| Reference and offer | What the maker describes | What that suggests for Focus Garden |
| --- | --- | --- |
| [CoffeePomodoro for Mac](https://apps.apple.com/ml/app/pomodoro-timer-coffeepomodoro/id6756186616?platform=mac) · [paid options](https://apps.apple.com/us/app/pomodoro-timer-coffeepomodoro/id6756186616) | The menu bar carries exact time. A drink empties during work. More cups, sounds and routines are available through Premium. | Show elapsed time with a **filling** cup. Test the direction explicitly. A full drink should mean it is ready to share. |
| [CatPod](https://swiftfox.studio/apps/catpod) · Mac, $3.99 lifetime listing | A cat curls up for focus, stretches at break, travels between displays and yields to full screen. The owner can add cats and a yarn toy. | Preserve one familiar cat at a stable location. Retain the existing nonactivating panel and use a small second hit target for a useful action. |
| [Cat Caffeine](https://store.steampowered.com/app/4681680/Cat_Caffeine/) · Steam, $5.99 base listing | A resizable café quiets down during focus. The owner collects earnings during a break and can dress the cats. | Move celebration after local save. An earned item stays available even when someone immediately starts another round. |
| [Still Open](https://store.steampowered.com/app/4668620/Still_Open_Taskbar_Cafe_Idle/) · Steam, $2.99 listing | The taskbar café changes with local time, includes project tracking, upgrades and mini-games. | Keep project continuity in the existing journal. A wall-clock change must never advance the focus cup or award a charm. |
| [Meow Fishery](https://store.steampowered.com/app/4317270/Meow_Fishery_Pomodoro/) · Steam, paid | A guest appears after focus. Feeding before the break can bring it into the next session. Offers 25/5 and 50/10 modes. | Make the transition meaningful. Anyone walking away at zero should receive the same saved credit as someone who clicks immediately. |
| [Cat On Chair](https://apps.apple.com/us/app/cat-on-chair-pomodoro-timer/id6746562271) · mobile, free with Pro | Sessions can give gifts or trash. Furniture and room changes create continuity. Pro includes coat styles, custom messages and a voice response. The listing says macOS compatibility is unverified. | Offer name, coat and a visible keepsake. Early work still counts. Avoid penalties, microphone access and a currency ledger. |
| [PomoCat](https://nucolab.itch.io/pomocat) · Mac, pay what you want | Click to pet, configure work and rest, earn additional cats through completed sessions. | A first tap should have a clear response. Separate affection from timing commands. |
| [Bongo Cat](https://store.steampowered.com/app/3419430/Bongo_Cat/) · Steam, free to play | Typing and clicking trigger paw movement, points and collectible hats. | High input volume is a poor measure of reading. Use explicit menu commands and give silent readers equal credit. |
| [Breaks](https://github.com/GjinPrelvukaj/Breaks) · open-source Mac reference | Menu timer, cycle templates, hotkeys and a focus journal. | Keep exact time and a keyboard route, restrict shortcuts to the open panel, and reuse the existing journal. |

## Cross-check against 3.0

| Moment | Existing evidence in this project | Choice and tradeoff | How to challenge it |
| --- | --- | --- | --- |
| Returning to work | [Studio](../Shared/Studio.swift) already starts a session without a form, reuses the selected project and tracks real elapsed time. | Retain one-action 25 minutes. A repeat action copies duration only. | Ask someone with two projects to predict where the record lands. |
| Mid-paragraph | [Desktop companion](../App/DesktopCompanion.swift) already separates dragging from petting and offers click-through. A pose alone conveys little about elapsed time. | Four coarse steps plus an explicit exact reading. A tiny cup may be hard to hit. | At 50%, default and 200% scale, measure wrong-target taps and progress interpretation. |
| A forced interruption | The [session model](../Shared/Model.swift) separates invested time from completion. The [photo path](../Shared/StudioFeatures.swift) already captures the project scene. | Accessories use cumulative saved time. A full cup response and photo require completion. Desktop choices leave the old scene intact. | End at 24:59, check the journal, then ask why there is no photo. |
| Taking a break | An idle mug in the previous artwork did not offer a rest timer. | Manual breaks work even for unscheduled reading. An extra click protects a person's choice to continue. | Observe how often people miss the break or think focus resumed automatically. |

## Field study to run next

**Sample.** Recruit twelve regular Mac users. Four primarily read or study, four type for sustained periods, four switch among meetings and documents. Include six who have bought a focus or desktop companion app, at least two keyboard-first users, two reduced-motion users and three multi-display users. Categories may overlap. Avoid recruiting only cat enthusiasts. Collect consent and let anyone stop. Use mock projects and blank documents.

1. **Day 0, 10 minutes.** Reconstruct yesterday's last interrupted focus block. Ask what was on screen, how they knew when to stop, what they paid for and which features they hid. Ask for behavior before showing the candidate.
2. **Day 1, 30 minutes.** Counterbalance 3.0 and 3.1 in each group. Start without creating a project, predict elapsed time from two unlabeled states, check exact time, pause, move the pet beside a text field, finish early and find the ledger. Complete a short round, rest, resume deliberately. Introduce pass-through and ask for recovery. Give no hints until a task is abandoned.
3. **Days 2–7.** Alternate versions in two three-day blocks, reverse order for half of each group. Ask for one daily entry covering the task type, chosen session, completed or early, whether the pet stayed visible, any unwanted interruption, and what prompted a return. No screen, key or pointer recording by default.
4. **Day 8, 15 minutes.** Ask them to explain the cup, the plant and an accessory separately, locate the most recent note, and choose which version to keep. Ask what they would miss before discussing price. Code observations independently by task, separate failures from preferences and review divergent cases.

**Observation sheet** — anonymous participant code, condition/order, task, first action, time to start, first interpretation, wrong target, focus lost, hint needed, result, reason, optional exact quote with consent. Report counts with denominators and medians by task and input style. Store only opt-in notes, delete identifiable notes after synthesis and honor withdrawals.

**Decision rules set before recruiting.** At least 10/12 should start within ten seconds and 9/12 should distinguish early and late without help. Require zero unexpected focus changes in controlled tasks. A single data loss or miscredited break blocks wider release. If three people mistake the direction, test a marked cup against the current design. If two miss the small target, enlarge the visible saucer and retest without adding invisible hit area. Compare each person's visible-use days and voluntary returns across both periods. A twelve-person study can expose usability faults. It cannot establish retention lift or willingness to pay at population scale.
