<!-- SPDX-License-Identifier: BSD-2-Clause-Patent -->
# 在本地试用 Liquid Glass 桌面键盘

本项目独立维护，Pad 上游没有合入或审查这份键盘。**只想看样式和手势时，先跑 Mac 测试即可。** 只有持有本人设备对应的完整构建、了解临时启动的开发者，才适合继续做镜像测试。

| 要验证什么 | 需要的环境 | 结果 |
|---|---|---|
| 布局、触摸、缩放、输入状态 | Apple 芯片 Mac | 离屏截图和模拟测试，不注册输入法 |
| 工具拒绝错包、旧构建和意外改动 | Python 3.12+、Git 和下述 Pad 源码 | 在临时目录跑测试，无需设备、KVM 或系统镜像 |
| 完整的试用镜像 | x86_64 Linux、KVM、自己的完整 Pad 构建、输入缓存和匹配的键盘 ZIP | 生成一个本地临时启动文件，不自动启动设备 |

## 1. 在 Mac 上核对键盘

键盘源码固定为 [v0.16.0 的 52441a42](https://github.com/tangyang666/ErhaiTouchKeyboard/tree/52441a42c9135e677ca96f94050cf51507e4d27b)。依赖见[构建和验证](README.md#构建和验证)。在新的目录中执行以下命令。

```sh
git clone --branch v0.16.0 --depth 1 https://github.com/tangyang666/ErhaiTouchKeyboard.git keyboard-source
cd keyboard-source
python3 build.py test
```

在 `.build/renders/` 查看样例。希望参与镜像测试时，先审阅源码，再用参考工具链构建本地输入包。

```sh
python3 build.py release
(cd dist && shasum -a 256 -c SHA256SUMS)
unzip -q dist/ErhaiTouchKeyboard-0.16.0.zip -d .build/verify
python3 build.py verify --app .build/verify/ErhaiTouchKeyboard.app
```

将核对过的 ZIP 原样放到自己 Linux 构建机的 `$HOME/ErhaiTouchKeyboard-0.16.0.zip`。本次固定的 SHA-256 如下。

```text
1f8e2ccd54dcdeca67901cbfb8c3870affc96e364105a70aaa329c26ddf5cb6a
```

工具链不同、解压后重新打包或使用旧的 0.4.1 都可能导致校验不符。发生不符时请停下核对来源和构建环境。不要改校验值。键盘有虚拟 HID 发键权限，文件一致性校验不能代替源码审查。

## 2. 在 Linux 上验证工具

使用本仓 `main` 的 [trial.py](trial.py)，它独立于先前的应用标签。Pad 构建工具取自[上游 03aee499](https://github.com/yzddmr6/onepluspad-2pro-macos/tree/03aee4990260644e69be3176de9745f4fc33c84d)。请使用可信的完整 Git 仓库。工具用 `git archive` 在临时目录提取固定提交，无需切换上游分支。

```sh
git clone https://github.com/tangyang666/ErhaiTouchKeyboard.git keyboard-trial
cd keyboard-trial
git clone --no-checkout https://github.com/yzddmr6/onepluspad-2pro-macos.git "$HOME/pad-sources"
export PAD_REPO="$HOME/pad-sources"
git -C "$PAD_REPO" cat-file -e '03aee4990260644e69be3176de9745f4fc33c84d^{commit}'
PAD_REPO="$PAD_REPO" python3 Tests/test_trial.py
```

已有包含该提交的本地仓库时，可跳过第二条 `git clone`，把 `PAD_REPO` 指向该仓库根目录。到这里无需准备或接入平板。

## 3. 生成仅供自己临时启动的镜像

**请先备份数据并准备可用的实体键盘。** 核对[构建环境](https://github.com/yzddmr6/onepluspad-2pro-macos/blob/03aee4990260644e69be3176de9745f4fc33c84d/docs/BUILD.md#构建用的电脑)、设备型号、系统版本、容量和[分区布局](https://github.com/yzddmr6/onepluspad-2pro-macos/blob/03aee4990260644e69be3176de9745f4fc33c84d/docs/BUILD.md#容量与分区)。版本号相同无法证明构建匹配。缺少原始材料或不确定时，请停在上一步。

以下示例假设你已保留匹配的 `tools/build bundle` 输出、原始文件和输入缓存。执行期间不要更改这些文件。按实际路径调整参数，输出位置必须在两个仓库、构建和缓存目录之外，文件名必须尚未使用。

```sh
python3 trial.py \
  --upstream "$PAD_REPO" \
  --keyboard "$HOME/ErhaiTouchKeyboard-0.16.0.zip" \
  --build "$HOME/erhai-macos/build" \
  --inputs "$HOME/erhai-macos/inputs" \
  --output "$HOME/keyboard-v0.16.0-RAM-ONLY.img"
```

- 工具只接受本地键盘包。上游构建依赖如 Linux 客体内核或 APFS 工具缺失时，上游脚本可能联网补齐依赖。离线使用前先准备完整缓存。
- 工具核对原始构建清单、键盘摘要、IMK 身份和 Data 链接，重建 Project 卷并复扫可执行文件。仅允许键盘的签名摘要改变，重新计算试用镜像的信任缓存。校验通过后生成权限为 `0600` 的新文件。
- 工具无法判断镜像与手上的设备是否匹配。只允许按[临时启动说明](https://github.com/yzddmr6/onepluspad-2pro-macos/blob/03aee4990260644e69be3176de9745f4fc33c84d/docs/BUILD.md#临时启动一个构建)的最后一步，用 `fastboot boot` 启动刚生成的文件。不要重新打包、刷写或分发镜像。正常重启恢复原启动路径，测试期间修改的文件、偏好和权限会保留。

## 4. 验证与退出

退出其他虚拟键盘。取下键盘盖，打开「文本编辑」的空白文档，试着跨左右两侧按 Shift 和字母，缩小再展开，旋转后点选两边的按键。登录与锁屏仍由系统处理。输入异常时用备用实体键盘保存工作并正常重启。

请在[本仓测试讨论](https://github.com/tangyang666/ErhaiTouchKeyboard/issues)留下机型、构建提交、显示缩放、应用、输入法、操作步骤和复现次数。请勿提交密码、序列号、无线地址、私人路径、完整日志、镜像或真实输入内容。
