#!/usr/bin/env python3
"""Create a Windows portable ZIP with the matching GPL core/application sources."""
from pathlib import Path
import shutil
import tempfile
import zipfile
from package_source import write_source

client = Path(__file__).resolve().parents[1]
build = client / 'build-win'
dist = client / 'dist'
dist.mkdir(exist_ok=True)
with tempfile.TemporaryDirectory(prefix='adv-windows-package-') as temporary:
    root = Path(temporary) / 'ADV NES'
    root.mkdir()
    for name in ['ADV NES.exe', 'SDL2.dll', 'adv-test.nes', '使用说明.txt']:
        shutil.copy2(build / name, root / name)
    shutil.copytree(build / 'licenses', root / 'licenses')
    write_source(root / 'source.zip')
    output = dist / 'ADV-NES-Windows-x64.zip'
    with zipfile.ZipFile(output, 'w', zipfile.ZIP_DEFLATED) as archive:
        for path in sorted(root.rglob('*')):
            if path.is_file(): archive.write(path, path.relative_to(root.parent).as_posix())
print(output)
