# Focus Garden · Windows 开发

以下约定仅适用于用户要求开发或维护 Windows 客户端的任务。

- 从 [Windows/README.md](Windows/README.md) 和 [接续记录](Windows/STATUS.md) 开始。先看实际分支、工作区和已有实现，按当前进度接续。已有项目或未提交改动时保留现场。
- Windows 实现和测试放在 `Windows/`。在独立分支开发，Apple 端、服务端和公开发布物保持原样，跨端变更另说。用户未要求发布时只交付本地结果。
- 优先后台构建、离屏测试和隔离的测试数据。需要切走用户当前窗口或操作其他应用时，先约定测试时段。禁止用个人任务、聊天记录或凭据做测试样本。
- 按 [Windows/ACCEPTANCE.md](Windows/ACCEPTANCE.md) 记录命令、实测和缺口。交接前更新 `Windows/STATUS.md`，指出下一项可以执行的工作。
