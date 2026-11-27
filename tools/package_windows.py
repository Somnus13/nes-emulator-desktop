#!/usr/bin/env python3
"""Stage a portable Windows folder next to the executable; zip it explicitly after checks."""
from pathlib import Path
import shutil
import sys

exe, sdl, fc, compiler = map(lambda p: Path(p).resolve(), sys.argv[1:])
output = exe.parent
if sdl.suffix.lower() != '.dll':
    raise SystemExit(f'Expected SDL2 runtime DLL, got {sdl}')
shutil.copy2(sdl, output / 'SDL2.dll')
shutil.copy2(fc / 'test-rom/adv-test.nes', output / 'adv-test.nes')
licenses = output / 'licenses'
licenses.mkdir(exist_ok=True)
client = Path(__file__).resolve().parents[1]
for name in ['COPYING.Nofrendo', 'AUTHORS.Nofrendo', 'LICENSE.GameStation']:
    (licenses / name).unlink(missing_ok=True)
for source, name in [
    (client / 'vendor/fceumm/Copying', 'COPYING.FCEUmm'),
    (client / 'vendor/fceumm/Authors', 'AUTHORS.FCEUmm'),
    (client / 'THIRD_PARTY.md', 'THIRD_PARTY.md'),
]:
    shutil.copy2(source, licenses / name)
# Official SDL2 development archives include LICENSE.txt at their root.
for parent in [sdl.parent, *sdl.parents]:
    candidate = parent / 'LICENSE.txt'
    if candidate.is_file():
        shutil.copy2(candidate, licenses / 'LICENSE.SDL2')
        break
else:
    raise SystemExit('SDL2 license missing')
toolchain = compiler.parent.parent
shutil.copy2(toolchain / 'LICENSE.TXT', licenses / 'LICENSE.LLVM')
for source in (toolchain / 'x86_64-w64-mingw32/share/mingw32').glob('COPYING*'):
    shutil.copy2(source, licenses / source.name)
(output / '使用说明.txt').write_text('''ADV NES · Windows x64

解压整个文件夹，双击 ADV NES.exe。保留旁边的 SDL2.dll。
Ctrl+O 打开 .nes，也可拖入文件；Ctrl+T 打开内置测试游戏。
默认：方向键移动，Z / X 对应 A / B，Enter 开始，右 Shift 选择。
“设置 → 键位绑定”可修改全部 8 个游戏按键，自动保存，也可恢复默认。
Ctrl+P 或 Esc 暂停，Ctrl+R 重置，F11 全屏，− / = 音量。
电池存档：%APPDATA%\\ADV\\NES\\（只有游戏本身支持电池存档才会保存）。
使用 FCEUmm 核心，支持 iNES / NES 2.0 及 Mapper 178 等卡带。
不支持 GBA、压缩包、FDS、即时存档。
Windows 10/11 x64；程序尚未经过 Windows 实机验证。

本软件使用 GPL-2.0-or-later FCEUmm 核心及 SDL2，许可证见 licenses。
完整源码及重新编译方法应与此压缩包一同提供。
''', encoding='utf-8-sig')
print(f'Windows runtime staged: {output}')
