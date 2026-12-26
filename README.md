<!-- SPDX-License-Identifier: BSD-2-Clause-Patent -->
# ErhaiTouchKeyboard

适配 [OnePlus Pad 2 Pro macOS](https://github.com/yzddmr6/onepluspad-2pro-macos) 的独立 Liquid Glass 桌面键盘。可用一只手拖动悬浮键盘，也可以把键盘分到屏幕两边，双手握持时用拇指输入。

**这是供系统构建使用的 InputMethodKit 面板。** 发布包只含已签名的面板和许可文件。请勿双击安装、覆盖系统输入法、修改辅助功能数据库或将 ZIP 刷入设备。本项目不提供整机镜像。

![分体键盘，两侧按键之间留出可触控区域](Tests/Examples/split.png)

<p align="center"><img src="Tests/Examples/floating.png" width="380" alt="悬浮键盘，右下角有听写和缩小键"></p>

上图来自 AppKit 离屏布局测试。悬浮示例的候选词使用固定测试数据，实际中文组词与选词由当前输入法处理。

## 如何试用

[分步测试指南](TRIAL.md) · [参与测试、反馈结果 #1](https://github.com/tangyang666/ErhaiTouchKeyboard/issues/1) · [键盘源码 v0.16.0](https://github.com/tangyang666/ErhaiTouchKeyboard/tree/v0.16.0)

**本项目由社区独立维护，Pad 上游没有合入或审查这份程序。** [v0.16.0](https://github.com/tangyang666/ErhaiTouchKeyboard/releases/tag/v0.16.0) 的键盘版本跟随 Pad 发行编号。请先审阅源码，确认构建与自己的设备、系统和磁盘布局匹配。

- 在 Apple 芯片 Mac 上可直接运行下方的 `python3 build.py test` 查看离屏布局。无需连接平板。
- 镜像试用使用本仓 `main` 的 [trial.py](trial.py)。工具读取本地 ZIP，从 Pad 仓库固定提交提取构建工具，核对原始清单和键盘签名摘要，只生成一个新的临时启动文件。请保留备用实体键盘。正常重启会恢复原启动路径，测试期间的文件、权限和偏好变更会保留。

## 键盘操作

- 退出可能同时运行的独立版虚拟键盘。取下键盘盖，点「文本编辑」的空白文档。菜单栏可控制自动展开、完全隐藏、大小和布局。
- 在停靠或分体模式拖动上沿调整高度。在悬浮模式拖动非按键区域、边或角，或用双指捏合。不同方向和布局分别记忆大小。
- 点右下角的键盘图标缩小，再点悬浮按钮展开。轻点麦克风会寻找当前应用的系统听写菜单。需事先开启听写，菜单操作可能需要系统辅助功能授权。长按使用 Control + Shift + F12，需要先把系统听写快捷键设成同一个组合。
- 键盘盖和外接设备由项目的 `erhai-osk` 决定是否占用输入。登录窗口和锁屏继续由 macOS 管理。请用无敏感信息的文档验证输入，不要提交密码、序列号、无线地址、个人路径或完整日志。

## 构建和验证

需要 Apple 芯片 Mac、Python 3.11 以上及带 `ld-classic` 的命令行工具。参考构建使用 Swift 6.3 和 macOS 26.4 SDK。发布包还需要 [rcodesign 0.29.0](https://github.com/indygreg/apple-platform-rs/releases/tag/apple-codesign%2F0.29.0)，通过 PATH 或 `RCODESIGN` 指定。部署目标是项目使用的 arm64e USR00，普通 Mac 只运行模拟测试。

```sh
python3 build.py test
python3 build.py release
(cd dist && shasum -a 256 -c SHA256SUMS)
unzip -q dist/ErhaiTouchKeyboard-0.16.0.zip -d .build/verify
python3 build.py verify --app .build/verify/ErhaiTouchKeyboard.app
```

测试运行宿主机策略与 IMK 客户端模拟、HID 报告记录器、离屏布局及当前测试进程的听写菜单。不会注册输入法、创建真实 HID、向外部应用发键或录音。布局截图写入 `.build/renders/`。

## 接入契约和验证范围

- `org.erhai.inputmethod.touchkeyboard`、`TouchKeyboardController` 和 `org.erhai.inputmethod.touchkeyboard_Connection` 与上游一致。应用使用 ad hoc 签名，唯一 entitlement 为 `com.apple.developer.hid.virtual.device`，运行依赖项目构建的信任缓存。
- 发键前检查活动用户、锁屏状态、面板和输入交接。键盘不读输入框正文。旧输入框的触摸和排队操作会在焦点交接时清空。没有网络服务、独立词库、语音识别后端或额外启动服务。
- 供 [dev 的键盘策略](https://github.com/yzddmr6/onepluspad-2pro-macos/commit/5a77dded) 测试。公开版依据 `erhai-keyboard-in-use` 和 HID 报告描述符识别外设。先前基于 v0.16.0 的本地原型在 OPD2409 完成临时启动并获用户初步试用反馈。该次试用不能覆盖公开版或其他板型。原版固定布局的 `--layout` 诊断在本面板上不可用，调用会退出。
- [试用工具的测试](Tests/test_trial.py)覆盖原始清单、键盘包校验、输出保护和失败清理。还需实机验证快速轻触、网页焦点、系统中文输入法、听写、翻折键盘盖、手写笔、锁屏与睡眠恢复。请在[本仓测试帖](https://github.com/tangyang666/ErhaiTouchKeyboard/issues/1)反馈。

## 来源

感谢 [GuangYiDing 和 OPPO Pad Mini 项目贡献者](https://github.com/GuangYiDing/OPPO-Pad-Mini-macOS-Release)、[dudu-cyan 的虚拟 HID 实现](https://github.com/yzddmr6/onepluspad-2pro-macos/pull/373) 和 [yzddmr6 及项目贡献者](https://github.com/yzddmr6/onepluspad-2pro-macos)。详见 [NOTICE](NOTICE)、[原始文件与摘要](Origins.json) 和 [许可证](LICENSE)。本项目独立维护。

## English

This independently maintained desktop palette supports floating, docked and split typing. The Pad project has not reviewed or merged it. Version v0.16.0 follows the Pad release number and retains the keyboard-cover policy from the dev branch. Keep the stock agent, login and lock screens. Run the Mac tests above or follow the [RAM-only trial guide](TRIAL.md) with your own matching build and local keyboard ZIP. Do not install or flash the ZIP. Rebooting restores the previous boot path. Files and settings changed during testing persist. The earlier OPD2409 trial used a local prototype. Please share results for this release in [issue #1](https://github.com/tangyang666/ErhaiTouchKeyboard/issues/1).
