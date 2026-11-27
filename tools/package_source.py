"""Write the complete corresponding desktop/core source without build artifacts or user ROMs."""
from pathlib import Path
import zipfile

def write_source(output):
    client = Path(__file__).resolve().parents[1]
    files = []
    for path in client.rglob('*'):
        if not path.is_file(): continue
        relative = path.relative_to(client)
        if any(part.startswith('build') or part in {'dist', '__pycache__', '.git'} for part in relative.parts): continue
        if path.suffix in {'.sav', '.tmp'} or path.name in {'key-bindings.cfg', '.DS_Store'}: continue
        if path.suffix == '.nes' and relative.as_posix() != 'test-rom/adv-test.nes': continue
        files.append(path)
    with zipfile.ZipFile(output, 'w', zipfile.ZIP_DEFLATED) as archive:
        for path in sorted(set(files)):
            archive.write(path, path.relative_to(client).as_posix())
