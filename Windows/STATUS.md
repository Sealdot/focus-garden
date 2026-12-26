# Windows 接续记录

**下一步 · M1 / W01–W04**　先在独立 Windows 分支上跑通透明桌宠和托盘。用 [空杯参考图](../docs/screenshots/companion/coffee/idle.png) 验证显示、拖动、鼠标穿透和焦点，再接入同一份专注状态。

| 项目 | 交接时的状态 |
| --- | --- |
| 参考代码 | [Mac v3.9.0 · ba94503](https://github.com/Sealdot/focus-garden/tree/ba94503baaaa27b5e526d7e8eecc618327642342) |
| Windows 工程 | 尚未创建。首选分支 `windows/mvp`，工程放在本目录 |
| 已备材料 | [技术路线](PORTING.md)、[交互规则](PRODUCT.md)、[验收步骤](ACCEPTANCE.md)、[专注样例](fixtures/focus.json)、[命中样例](fixtures/hit-tests.json) |
| Windows 实测 | 尚未执行构建、自动化或真机验收。没有 Windows 安装包 |
| 暂缓 | 自动获取 AI 状态、真实订阅调用、麦克风状态、天气、手机配对及公开发版 |

## 下次怎么接

先看 `git status --short --branch`、`git log -3 --oneline` 和磁盘上的工程。记录落后于代码时先补核验。每轮替换顶部的下一步和表格现状，另按以下格式保留最近一次能复现的结果。

```text
日期、分支、被测提交或未提交差异摘要
Windows 版本、架构、SDK 和实际屏幕配置
完成项及可重复的操作
构建、测试、打包命令及结果
W 编号、实际观察、证据位置、仍未验证的条件
本地产物相对路径及 SHA-256（如有）
下一步动作及阻塞条件（如有）
```

原始日志、设备信息和截图留在本机，公开记录只写脱敏结论。缺少实体屏幕、交互许可或外部服务时，把对应测试列为未验，继续可独立完成的部分。
