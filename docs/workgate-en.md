# WorkGate for Mac

[简体中文](mac-work-gate.md) · [Download WorkGate 3.17.1](https://github.com/Sealdot/focus-garden/releases/download/v3.17.1/FocusGarden-3.17.1-WorkGate.zip)

WorkGate is optional. You can use the timer, to-dos, cat and AI task alerts without it. It lets a tool you configure wait for a good time to start an Xcode job or boot a specific simulator. The app does not run arbitrary shell commands.

1. Open the public Mac app. In the default library, select **Paw → More → Computer care**, enable monitoring, then open **Coordinate jobs** and enable scheduling.
2. Keep both Python files in the same trusted folder. Use Python 3.9 or newer and your existing Xcode tools. Start in the project’s working directory. Use this format for a build you already have permission to run, replacing the path, project and scheme.
3. Check the project, action and configuration in the paw menu. Approve that request once or defer it. After you approve a job, the paw menu clears its request. You can still check progress and missing receipts under **Computer care → Coordinate jobs**. A scheduling choice never grants permission in the calling tool.

```sh
python3 /path/to/garden_run.py --pet --edition mac --tool Terminal -- \
  xcodebuild -project Example.xcodeproj -scheme Example -configuration Release build
```

Use `--edition mac` with the GitHub app. Keep the original tool’s permission checks and device queue. Avoid holding an outer lock that the runner needs. Only commands routed through the helper can wait here. Tool names are caller-supplied labels.

The request can remain queued after you approve it. WorkGate checks CPU load, swap activity and memory pressure before starting. A sustained yellow memory warning can clear the check when CPU and swap activity have stayed low. The app also checks heat and available storage. If the app disappears or a permit expires, check the original request before trying again. Cancelling a waiting request leaves running processes alone.

The optional `garden_agent.py` adapter supports explicitly configured Codex, Devin and Antigravity routes. Downloading this archive does not install hooks. Keep any existing approval prompts in place.
