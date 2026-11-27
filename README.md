# ADV NES · Mac / Windows 客户端

可独立构建的 NES 模拟器，使用 FCEUmm 核心（含 Mapper 178 支持）；
macOS 菜单和文件选择使用 AppKit，Windows 使用 Win32；显示、输入和声音使用 SDL2。
无需连接 ADV 设备，也无需 SD 卡。项目文件夹可单独作为 GitHub 仓库。
下文构建命令均从本项目目录执行。

当前打包版本适用于 **Apple Silicon / macOS 15 或更新系统**。
SDL2 动态库已随应用打包，使用成品时不需要安装 Homebrew 或 SDL。
这是本地 ad-hoc 签名的开发版本，未做 Apple 公证。

## 启动

双击 `build/ADV NES.app`，也可以在仓库根目录执行：

```sh
open 'build/ADV NES.app'
```

欢迎页点击“打开游戏”，或按 `⌘O` 选择本地 `.nes` 文件。
也可以把 `.nes` 文件拖进窗口，或在 Finder 的“打开方式”中选择本应用。
先用“文件 → 打开内置测试游戏”（`⌘T`）验证。
测试应显示整屏黑、红、绿、蓝紫色竖条；按住 `Z` 后黑条变白并发声，松开恢复。

## 操作

- 默认方向键：移动；游戏按键可通过“设置 → 键位绑定”修改。
- `Z / X`：A / B；`Enter`：Start；右 `Shift`：Select。
- `⌘P` 或 `Esc`：暂停 / 继续；切换到其他应用时会自动暂停。
- `⌘R`：重新开始当前游戏。
- `⌘O`：切换游戏；`⌘W`：关闭当前游戏、回到欢迎页。
- `− / =`：调音量；`⌥⌘M`：静音 / 恢复。
- `⌘1` 到 `⌘4`：1 到 4 倍窗口大小；`⌃⌘F`：全屏。
- `⌘Q` 或关闭窗口：保存电池存档并退出。

画面原始分辨率为 256×240，窗口内优先使用整数倍缩放和黑边。
按核心报告的 NTSC / PAL 帧率运行，声音为 48kHz 双声道。

## 自定义键位

菜单“设置 → 键位绑定…”（Mac `⌘,` / Windows `Ctrl+,`）打开设置面板。
点击上、下、左、右、Select、Start、A 或 B，再按下需要的键即可。

- 绑定立即生效并自动保存；重启、切换游戏后保留。
- 绑定到已占用的按键时，两项自动交换。
- “恢复默认”恢复方向键、右 Shift、Enter、Z/X；“完成”返回游戏。
- 录入中按 Esc 取消本次录入，再按 Esc 返回。
- 支持 Tab / 上下键选择项目，Enter 或空格开始录入。
- Esc、F11、减号和等号，以及 Ctrl / Command / Alt 为功能或菜单保留。
- 游戏中打开设置会暂停，关闭面板恢复打开前的暂停状态。

键位保存在存档目录下的 `key-bindings.cfg`，与游戏电池存档独立。

## 文件和存档

支持 iNES / NES 2.0 `.nes` 格式，单文件最大 64MiB，Mapper 需由 FCEUmm 支持。
桌面版包含 Mapper 178，以及新版核心实现的更多特殊卡带。
当前界面不支持压缩包、VS/PlayChoice、FDS 磁盘及 GBA。
使用此核心不代表所有商业游戏、改版和特殊 Mapper 功能均兼容。

电池存档保存到：

```text
~/Library/Application Support/ADV/NES/
```

每个 ROM 通过内容 SHA-256 的前 16 个十六进制字符关联独立 `.sav` 文件。
同名但内容不同的游戏不会覆盖彼此；同一 ROM 改名后仍能读取存档。
游戏运行期间约每 10 秒检查保存；切换、重置或退出时也会保存。
文件先写临时副本、同步，再原子替换；失败时保留之前的存档。
沿用旧版 ROM 内容散列和文件名；允许导入较小的旧 SRAM 文件。
存档大于新核心提供的空间时会报错并保留原文件，不能保证所有游戏跨核心存档兼容。
当前没有即时存档（save state）操作，只有游戏本身的 SRAM 电池存档。

## 从源码构建

需要 Xcode Command Line Tools、CMake、Python 3、SDL2 开发库。
SDL2 可安装到 Homebrew 默认位置，或通过 `CMAKE_PREFIX_PATH` 指定。

```sh
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release
cmake --build build -j 6
ctest --test-dir build --output-on-failure
```

构建后会复制 SDL2 动态库、测试 ROM 和许可文件到 `.app`，并重新进行本地签名。
`package_app.py` 从 SDL2 安装根目录读取 `LICENSE.txt`。
最低系统版本也取决于所用 SDL2 动态库；当前成品按 macOS 15 构建。

可直接传入文件：

```sh
'build/ADV NES.app/Contents/MacOS/ADV NES' --rom '/绝对路径/game.nes'
```

## 验证范围

自动测试运行打包后的真实可执行程序及 SDL 适配层，使用 dummy 音视频设备：

- 执行内置 ROM，逐像素检查三阶段画面。
- 注入 SDL 键盘事件，验证 A 键按下和松开、APU 非零音频生成。
- 注入 SDL 文件拖入事件，验证同一打开路径。
- 两次独立启动验证 SRAM 的保存和恢复。
- 验证 NES 2.0 正常加载，无效/截断文件和未知 Mapper 被拒绝。
- 验证过大的旧存档不会在加载失败时被覆盖。
- 校验渲染截图的输出格式。
- 通过 SDL 鼠标/键盘事件验证改键、冲突交换、保留键、取消和恢复默认。
- 重启加载自定义按键后运行真实 ROM，验证重绑定的 A 键和音频输出。
- 验证设置面板打开和关闭时保留原有暂停状态，损坏配置回退默认值。

实际窗口也经过原生文件选择、游戏画面和暂停/继续检查。
自动音频测试不等于扬声器听感验证；具体游戏兼容性仍需实际游玩确认。

## 结构和许可

本项目独立包含 `src`、`vendor/fceumm`、`test-rom`、`tools` 与 CMake 配置。
无需读取本项目目录外的 ADV 固件、核心或测试资源。
切换和重置游戏通过保存 SRAM 后重新执行客户端完成。

FCEUmm 来源、固定版本和第三方许可见 [THIRD_PARTY.md](THIRD_PARTY.md)。
桌面程序按 GPL-2.0-or-later 发布，完整条款见 [LICENSE](LICENSE)。
Mac 应用资源和 Windows ZIP 均附带对应源码 `source.zip` 与许可证。

## GitHub 仓库

项目地址：[Somnus13/nes-emulator-desktop](https://github.com/Somnus13/nes-emulator-desktop)。

```sh
git clone https://github.com/Somnus13/nes-emulator-desktop.git
cd nes-emulator-desktop
```

项目忽略构建结果、发行 ZIP、存档和用户游戏；仅收录原创 `test-rom/adv-test.nes`。
Mac/Windows 成品可放在 GitHub Releases，代码仓库保留源文件。

## Windows 便携版

`dist/ADV-NES-Windows-x64.zip` 解压后，双击 `ADV NES.exe`。
请保留同目录的 `SDL2.dll` 和 `adv-test.nes`，无需安装开发工具。
面向 Windows 10/11 x64；当前已交叉编译并检查 PE 架构和 DLL 依赖，
尚未在 Windows 实机运行验证。Mac 的回归测试不能替代 Windows 实机测试。

Windows 使用 `Ctrl` 替代大多数 `⌘` 快捷键：
`Ctrl+O` 打开、`Ctrl+T` 测试、`Ctrl+P` 暂停、`Ctrl+R` 重置、
`Ctrl+W` 关闭游戏、`Ctrl+Q` 退出、`Ctrl+M` 静音，`F11` 全屏。
方向键、Z/X、Enter、右 Shift 和音量键与 Mac 相同。
电池存档在 `%APPDATA%\ADV\NES\`。
游戏、存档、文件对话框和启动参数按 Unicode 路径处理。

### 在 Mac 上交叉编译 Windows x64

使用官方 [llvm-mingw 20261117](https://github.com/mstorsjo/llvm-mingw/releases/tag/20261117)
的 `ucrt-macos-universal` 包，以及
[SDL2 2.32.6](https://github.com/libsdl-org/SDL/releases/tag/release-2.32.6)
的 `SDL2-devel-2.32.6-mingw.tar.gz`。依赖解压在仓库外。

```sh
export ADV_MINGW_ROOT='/绝对路径/llvm-mingw-20261117-ucrt-macos-universal'
cmake -S . -B build-win \
  -DCMAKE_TOOLCHAIN_FILE=cmake/windows-x64.cmake \
  -DCMAKE_BUILD_TYPE=Release \
  -DSDL2_DIR='/绝对路径/SDL2-2.32.6/x86_64-w64-mingw32/lib/cmake/SDL2'
cmake --build build-win -j 6
python3 tools/package_dist.py
```

`package_dist.py` 生成便携 ZIP，内含核心与客户端对应源码，方便修改后重新链接。
C++ 运行库静态链接；SDL2.dll 动态分发，附带所需许可证。

### 在 Windows 上构建和测试

安装 CMake、Ninja、Python 3，下载同版本 llvm-mingw 的 `ucrt-x86_64.zip`
及上述 SDL2 MinGW 开发包。下面从仓库根目录执行 PowerShell，替换依赖路径：

```powershell
$env:PATH = "C:\deps\llvm-mingw\bin;" + $env:PATH
cmake -S . -B build-win -G Ninja `
  -DCMAKE_BUILD_TYPE=Release `
  -DCMAKE_C_COMPILER=x86_64-w64-mingw32-clang.exe `
  -DCMAKE_CXX_COMPILER=x86_64-w64-mingw32-clang++.exe `
  -DSDL2_DIR=C:/deps/SDL2-2.32.6/x86_64-w64-mingw32/lib/cmake/SDL2
cmake --build build-win
ctest --test-dir build-win --output-on-failure
python tools/package_dist.py
```

此构建配置使用 GNU 风格编译选项，要求 llvm-mingw，不支持直接用 MSVC。
自动测试包括带中文和空格的游戏、存档路径。还应在真实窗口中检查：
打开/拖入游戏、菜单响应、暂停/声音、切换/重置、存档后退出再启动。
