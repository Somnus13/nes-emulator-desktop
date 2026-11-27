#!/usr/bin/env python3
"""Bundle the existing SDL2 dylib, licenses and test ROM, then ad-hoc sign."""
from pathlib import Path
import shutil
import subprocess
import sys
from package_source import write_source

app, sdl, fc = map(Path, sys.argv[1:])
executable = app / 'Contents/MacOS/ADV NES'
frameworks = app / 'Contents/Frameworks'
resources = app / 'Contents/Resources'
frameworks.mkdir(exist_ok=True)
resources.mkdir(exist_ok=True)
library = frameworks / 'libSDL2.dylib'
shutil.copy2(sdl.resolve(), library)
library.chmod(0o755)
original_id = subprocess.check_output(['otool', '-D', str(sdl)], text=True).splitlines()[1].strip()
subprocess.run(['install_name_tool', '-id', '@rpath/libSDL2.dylib', str(library)], check=True)
subprocess.run(['install_name_tool', '-change', original_id,
                '@executable_path/../Frameworks/libSDL2.dylib', str(executable)], check=True)
shutil.copy2(fc / 'test-rom/adv-test.nes', resources / 'adv-test.nes')
client = Path(__file__).resolve().parents[1]
for name in ['COPYING.Nofrendo', 'AUTHORS.Nofrendo', 'LICENSE.GameStation']:
    (resources / name).unlink(missing_ok=True)
shutil.copy2(client / 'vendor/fceumm/Copying', resources / 'COPYING.FCEUmm')
shutil.copy2(client / 'vendor/fceumm/Authors', resources / 'AUTHORS.FCEUmm')
shutil.copy2(client / 'THIRD_PARTY.md', resources / 'THIRD_PARTY.md')
shutil.copy2(sdl.resolve().parents[1] / 'LICENSE.txt', resources / 'LICENSE.SDL2')
write_source(resources / 'source.zip')
subprocess.run(['codesign', '--force', '--sign', '-', str(library)], check=True)
subprocess.run(['codesign', '--force', '--deep', '--sign', '-', str(app)], check=True)
print(f'Packaged: {app}')
