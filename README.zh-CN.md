<p align="center"><a href="README.md">English</a> · <strong>简体中文</strong></p>

<h1 align="center">时景</h1>

<p align="center">
  <strong>栗子陪你专注，替你等 AI，也记得你上次写到哪儿。</strong><br>
  在桌面上养一只像素猫。写作时看杯碟就知道进度，回到电脑前还能接着做。
</p>

<p align="center">
  <a href="https://github.com/Sealdot/focus-garden/releases/download/v3.17.4/FocusGarden-3.17.4-Mac.zip"><strong>下载 Mac 版</strong></a> ·
  <a href="https://github.com/Sealdot/focus-garden/releases/download/windows-v1.14.0/FocusGarden-Windows-1.14.0-win-x64.zip"><strong>Windows 11 体验版</strong></a> ·
  <a href="#下载安装">安装说明</a> · <a href="docs/releases/v3.17.4.zh-CN.md">本次更新</a>
</p>

<p align="center">
  <a href="https://github.com/Sealdot/focus-garden/raw/refs/heads/main/docs/art/focus-garden-day-zh.mp4">
    <picture>
      <source media="(prefers-reduced-motion: reduce)" srcset="docs/art/focus-garden-day-zh.png">
      <img src="docs/art/focus-garden-day-zh.gif" width="864" alt="写园艺通讯时，栗子趴在咖啡杯旁。配图处理完成后它来报信，晚上再选回待办，继续给照片加图注。">
    </picture>
  </a><br>
  <sub><a href="https://github.com/Sealdot/focus-garden/raw/refs/heads/main/docs/art/focus-garden-day-zh.mp4">观看 20 秒中文短片</a> · 场景插画与任务均为模拟演示</sub>
</p>

## 跟栗子过一天

**早上 9 点，先写 25 分钟。** 点 Mac 菜单栏或 Windows 任务栏里的爪印，输入「写园艺通讯」，开始专注。收起小卡，栗子旁边的杯碟会随进度亮起四格。

**写到一半，配图交给 AI。** 让 Codex 调整照片尺寸，给这一轮选「完成时提醒」。你继续写，栗子等结果。只想知道等了多久，也能单独开「等待计时」，等待时间不会计入专注。

**傍晚回来，继续给照片加图注。** 收工前，在专注记录里选「留到下次」，写下「给照片加图注」。晚上选回这条待办，就能看见下一步。准备好再按开始，计时由你决定。

## 一件事分几轮做，也能看清进度

在菜单栏爪印里随手记下的事，打开 **更多 → 打开工作室 → 待办** 就能看到。点「去专注」，下一步会跟着任务一起带回计时页。

<p align="center">
  <img src="docs/art/studio-317/todos-zh.png" width="48%" alt="工作室待办清单中，写园艺通讯已专注两轮，共 25 分钟，下一步是给照片加图注。">
  <img src="docs/art/studio-317/focus-zh.png" width="48%" alt="工作室专注页已选中写园艺通讯，并显示下一步，等待手动开始。"><br>
  <sub>Mac 3.17 工作室 · 使用虚构任务和隔离资料库生成</sub>
</p>

结束一轮，待办会继续留在清单里。点标题可以回看每轮手记，打开「爪印日历」可以按天回顾。等整件事做完，再把它勾掉。

| 什么时候用 | 在 Mac 上怎么做 |
| --- | --- |
| 写着写着，突然想起另一件事 | 在爪印里顺手记一条待办，正在进行的专注不会停。 |
| 开会或想安静一会儿 | 让栗子在会议期间暂时躲起来，或暂停气泡，空下来再点爪印看消息。 |
| 等一项耗时的 AI 任务 | 打开「更多 → 提醒与聊天 → 任务提醒」，选要关注的任务。需要授权时，由你亲自决定。 |
| 电脑正忙，想把编译往后排 | 在「更多 → 照看电脑」里单独开启重任务协调。只有接入的工具能提交任务。[查看接入说明](docs/mac-work-gate.md) |

**专注、待办和手记可以离线用，无需账号。** Mac 待办保存在当前本机资料库里。是否把待办标题写入专注记录，由你选择。任务提醒可单独开启，Mac 支持 Codex 和 Devin Local，Windows 体验版支持本机 Codex 和脚本。

## 下载安装

### Mac 版

[下载 3.17.4（45）](https://github.com/Sealdot/focus-garden/releases/download/v3.17.4/FocusGarden-3.17.4-Mac.zip) · macOS 14 及以上 · Apple 芯片和 Intel 通用 · [校验值](https://github.com/Sealdot/focus-garden/releases/download/v3.17.4/SHA256SUMS.txt)

升级前先备份资料并退出旧版。解压后把 **FocusGarden.app** 拖到「应用程序」，打开后在菜单栏找爪印。程序坞里没有常驻图标。点工作室右上角的地球图标，可以切换简体中文和英文。

公开版沿用原 GitHub 版的资料库，与独立的本机预览版分开存储。应用为本地签名，未经 Apple 公证。如果系统拦截，可选择[从源码构建](#从源码构建)。

### Windows 体验版

[下载 1.14.0](https://github.com/Sealdot/focus-garden/releases/download/windows-v1.14.0/FocusGarden-Windows-1.14.0-win-x64.zip) · Windows 11 x64 · [校验值](https://github.com/Sealdot/focus-garden/releases/download/windows-v1.14.0/SHA256SUMS.txt) · [使用指南](Windows/README.md)

完整解压到新的可写目录，运行 **FocusGarden.Windows.exe**，在通知区域找爪印。体验版未签名。升级时先退出旧版，备份 **Data** 文件夹，复制到新程序旁后再启动。

## 使用指南

[桌宠、爪印和工作室](docs/mac-navigation.md) · [分几轮完成待办](docs/mac-todos.md) · [AI 提醒和等待计时](docs/mac-ai-wait.md) · [音量保护](docs/mac-volume.md) · [历版功能图解](docs/feature-tour.md)

[iPhone 开发版](docs/phone-focus.md)可在受信任的局域网内与 Mac [直接配对](docs/nearby-sync.md)。手机端需自行编译。这次配对验证使用同一台 Mac 上的两个隔离资料库，未做手机真机联调。

## 从源码构建

Mac 需要完整的 Xcode、命令行工具和 Python 3。仓库已包含 Xcode 工程。以下命令以独立资料库启动，方便试用。

```sh
git clone https://github.com/Sealdot/focus-garden.git
cd focus-garden
xcodebuild -project FocusGarden.xcodeproj -scheme GardenMac \
  -configuration Release -destination 'generic/platform=macOS' \
  -derivedDataPath .build/mac/Derived -jobs 2 build
open -n -g .build/mac/Derived/Build/Products/Release/FocusGarden.app \
  --args --library brew-preview
```

再次使用相同的资料库名称可以继续试用。换一个名称即可重新开始。[回归测试与源码结构](README.md#verify-a-checkout) · [Windows 构建说明](Windows/README.md) · [设计规范](docs/design-system.md)
