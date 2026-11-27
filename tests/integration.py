#!/usr/bin/env python3
"""Exercise the packaged desktop binary, SDL event path, renderer, APU and SRAM."""
from pathlib import Path
import json
import os
import subprocess
import sys
import tempfile

binary, test_rom = map(lambda p: Path(p).resolve(), sys.argv[1:])
environment = dict(os.environ, SDL_VIDEODRIVER='dummy', SDL_AUDIODRIVER='dummy')
with tempfile.TemporaryDirectory(prefix='adv-mac-integration-') as temporary:
    root = Path(temporary)
    saves = root / '中文 存档'
    def run(rom, name, expected=0, drop=False, bindings=False):
        report = root / (name + '.json')
        image = root / (name + '.bmp')
        result = subprocess.run([
            str(binary), *(['--self-test-bindings'] if bindings else []), '--self-test-drop' if drop else '--self-test', str(rom), '--data-dir', str(saves),
            '--report', str(report), '--screenshot', str(image)
        ], env=environment, capture_output=True, text=True, timeout=15)
        assert result.returncode == expected, (name, result.returncode, result.stderr)
        if expected:
            assert not image.exists(), name
            return result.stderr
        data = json.loads(report.read_text())
        assert data['frames'] == 299 and data['verified_frames'] == 3, data
        assert data['audible_samples'] > 0 and data['saved'], data
        assert image.read_bytes()[:2] == b'BM'
        return data
    run(test_rom, 'render-audio-input')
    run(test_rom, 'drop-event', drop=True)
    assert run(test_rom, 'bindings-panel', bindings=True)['a_scancode'] == 6
    assert run(test_rom, 'bindings-reload')['a_scancode'] == 6
    assert (saves / 'key-bindings.cfg').exists()
    (saves / 'key-bindings.cfg').write_text('ADV_NES_KEYS 1\n82 81 80 79 229 40 27 27\n')
    assert run(test_rom, 'invalid-bindings-fallback')['a_scancode'] == 29
    battery = bytearray(test_rom.read_bytes()); battery[6] |= 2
    battery_rom = root / '中文 游戏.nes'; battery_rom.write_bytes(battery)
    assert run(battery_rom, 'battery-first')['initial_sram_byte'] == 0
    files = list(saves.glob('*.sav'))
    assert len(files) == 1 and files[0].read_bytes()[0] == 0x5a
    assert run(battery_rom, 'battery-second')['initial_sram_byte'] == 0x5a
    invalid = root / 'invalid.nes'; invalid.write_bytes(b'not a ROM')
    assert 'Not an iNES ROM' in run(invalid, 'invalid', 2)
    truncated = root / 'truncated.nes'; truncated.write_bytes(test_rom.read_bytes()[:32])
    assert 'Truncated ROM' in run(truncated, 'truncated', 2)
    nes2 = bytearray(test_rom.read_bytes()); nes2[7] |= 8
    nes2_rom = root / 'nes2.nes'; nes2_rom.write_bytes(nes2)
    run(nes2_rom, 'nes2-supported')
    unsupported = bytearray(test_rom.read_bytes()); unsupported[6] |= 0xf0; unsupported[7] = 0xf8; unsupported[8] = 15
    unsupported_rom = root / 'unsupported.nes'; unsupported_rom.write_bytes(unsupported)
    assert 'FCEUmm' in run(unsupported_rom, 'unsupported', 2)
    # A larger existing save must survive a failed load unchanged.
    good_save = files[0].read_bytes()
    files[0].write_bytes(good_save + bytes(65536))
    original = files[0].read_bytes()
    assert '电池存档' in run(battery_rom, 'oversized-save', 2)
    assert files[0].read_bytes() == original
    files[0].write_bytes(good_save)
    assert not list(saves.glob('*.tmp')), 'unfinished save writes'
print('Desktop: SDL rendering/input/audio, battery save/reload, bindings UI/persistence and NES 2.0, invalid ROMs and oversized-save preservation passed')
