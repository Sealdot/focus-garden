# WorkGate for Mac

[简体中文](mac-work-gate.md) · [Download WorkGate 3.17.4](https://github.com/Sealdot/focus-garden/releases/download/v3.17.4/FocusGarden-3.17.4-WorkGate.zip)

WorkGate is optional. You can use the timer, to-dos, cat and AI task alerts without it. It lets a tool you configure wait for a good time to start an Xcode job or boot a specific simulator. The app does not run arbitrary shell commands.

1. Open the public Mac app. In the default library, select **Paw → More → Computer care**, enable monitoring, then open **Coordinate jobs** and enable scheduling.
2. Keep both Python files in the same trusted folder. Use Python 3.9 or newer and your existing Xcode tools. Start in the project’s working directory. Use this format for a build you already have permission to run, replacing the path, project and scheme.
3. Check the project, action and configuration in the paw menu. Approve that request once or defer it. After you approve a job, the paw menu clears its request. You can still check progress and missing receipts under **Computer care → Coordinate jobs**. A scheduling choice never grants permission in the calling tool.

```sh
python3 /path/to/garden_run.py --pet --edition mac --tool Terminal -- \
  xcodebuild -project Example.xcodeproj -scheme Example -configuration Release build
```

Use `--edition mac` with the GitHub app. Approve one job or grant permission for similar jobs today. Viewing the queue does not grant permission. Automatic scheduling for newly authorized agent jobs is limited to the separate local preview. Keep the original tool’s permission checks and device queue. Avoid holding an outer lock that the runner needs. Only commands routed through the helper can wait here. Tool names are caller-supplied labels.

The request can remain queued after you approve it. WorkGate checks CPU load, swap activity and memory pressure before starting. A sustained yellow memory warning can clear the check when CPU and swap activity have stayed low. The app also checks heat and available storage. If the app disappears or a permit expires, check the original request before trying again. Cancelling a waiting request leaves running processes alone.

The optional `garden_agent.py` adapter supports explicitly configured Codex, Devin and Antigravity routes. Downloading this archive does not install hooks. Keep any existing approval prompts in place.

### Switching coordination on and off

Update both [garden_agent.py](../Scripts/garden_agent.py) and [garden_run.py](../Scripts/garden_run.py) in the directory your tools use. Older adapters continue forwarding commands. The new adapter checks the default library of the selected edition for each new job. The preview and public apps have separate settings.

- Turn off either Computer care or Coordinate jobs to run commands with their original arguments. Devin and Antigravity leave the command unchanged. Codex and previously wrapped commands run directly. The original permission checks, project locks and device queue still apply. No WorkGate request is created.
- Turn on both switches to schedule new jobs. Pausing alerts does not pause scheduling. Quitting the app while scheduling is enabled can leave jobs waiting for a permit.
- Turning off coordination returns waiting jobs to the caller and leaves running jobs alone. Check the original request after cancellation, timeout or a missing receipt. The adapter never resubmits a queued job. Explicit `garden_run.py --pet` commands still require a permit.
