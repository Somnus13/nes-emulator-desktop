#!/usr/bin/env python3
"""Generate an original, redistributable NROM test cartridge (no game assets).

Four vertical tile colors check the display. Holding NES A changes the backdrop
and enables a square-wave tone to check the speaker.
Run with Python 3; no packages or assembler required.
"""
from pathlib import Path


def build_rom():
    code = bytearray()
    labels = {}
    fixups = []

    def emit(*values):
        code.extend(values)

    def label(name):
        labels[name] = 0x8000 + len(code)

    def branch(opcode, target):
        emit(opcode, 0)
        fixups.append((len(code) - 1, target, True))

    def jump(target):
        emit(0x4C, 0, 0)
        fixups.append((len(code) - 2, target, False))

    label('reset')
    emit(0x78, 0xD8, 0xA2, 0xFF, 0x9A, 0xE8)  # SEI, CLD, stack, X=0
    emit(0x8E, 0x00, 0x20, 0x8E, 0x01, 0x20)  # disable NMI/rendering
    emit(0xA9, 0x40, 0x8D, 0x17, 0x40)  # disable APU frame IRQ
    emit(0x8E, 0x10, 0x40)  # disable DMC IRQ
    for target in ['warmup1', 'warmup2']:
        label(target)
        emit(0x2C, 0x02, 0x20)  # BIT PPUSTATUS
        branch(0x10, target)
    # Pulse 1, about 440 Hz, muted until A is held. Halt length counter.
    emit(0xA9, 1, 0x8D, 0x15, 0x40)
    emit(0xA9, 0xB0, 0x8D, 0x00, 0x40)
    emit(0xA9, 0, 0x8D, 0x01, 0x40)
    emit(0xA9, 0xFD, 0x8D, 0x02, 0x40)
    emit(0xA9, 0x08, 0x8D, 0x03, 0x40)
    emit(0xA9, 0x3F, 0x8D, 0x06, 0x20, 0xA9, 0x00, 0x8D, 0x06, 0x20)
    emit(0xA2, 0x00)
    label('palette_loop')
    emit(0xBD, 0, 0)
    fixups.append((len(code) - 2, 'palette', False))
    emit(0x8D, 0x07, 0x20, 0xE8, 0xE0, 0x20)
    branch(0xD0, 'palette_loop')
    emit(0xA9, 0x20, 0x8D, 0x06, 0x20, 0xA9, 0, 0x8D, 0x06, 0x20)
    emit(0xA0, 4, 0xA2, 0)
    label('tiles')
    emit(0x8A, 0x29, 3, 0x8D, 0x07, 0x20, 0xE8)
    branch(0xD0, 'tiles')
    emit(0x88)
    branch(0xD0, 'tiles')
    # Clear the nametable attributes to palette 0.
    emit(0xA9, 0x23, 0x8D, 0x06, 0x20, 0xA9, 0xC0, 0x8D, 0x06, 0x20)
    emit(0xA9, 0, 0xA2, 64)
    label('attributes')
    emit(0x8D, 0x07, 0x20, 0xCA)
    branch(0xD0, 'attributes')
    emit(0xA9, 0, 0x8D, 0x05, 0x20, 0x8D, 0x05, 0x20)
    emit(0xA9, 0x0A, 0x8D, 0x01, 0x20)  # background on, left edge visible
    label('frame')
    emit(0x2C, 0x02, 0x20)
    branch(0x10, 'frame')
    emit(0xA9, 1, 0x8D, 0x16, 0x40, 0xA9, 0, 0x8D, 0x16, 0x40)
    emit(0xAD, 0x16, 0x40, 0x29, 1)
    branch(0xF0, 'released')
    emit(0xA9, 0xBF, 0x8D, 0x00, 0x40)
    emit(0xA9, 0x30)  # white backdrop when A pressed
    jump('set_color')
    label('released')
    emit(0xA9, 0xB0, 0x8D, 0x00, 0x40)
    emit(0xA9, 0x0F)  # black backdrop when released
    label('set_color')
    emit(0x85, 0, 0xA9, 0x3F, 0x8D, 0x06, 0x20, 0xA9, 0, 0x8D, 0x06, 0x20)
    emit(0xA5, 0, 0x8D, 0x07, 0x20, 0xA9, 0)
    # PPUADDR=$3F00 also changes the temporary nametable-select bits.
    # PPUSCROLL alone does not clear them: restore PPUCTRL's nametable 0,
    # then reset the scroll before the next visible frame.
    emit(0x8D, 0x00, 0x20, 0x8D, 0x05, 0x20, 0x8D, 0x05, 0x20)
    jump('frame')
    label('interrupt')
    emit(0x40)  # RTI
    label('palette')
    emit(*([0x0F, 0x16, 0x2A, 0x12] * 8))
    for pos, target, relative in fixups:
        address = labels[target]
        if relative:
            delta = address - (0x8000 + pos + 1)
            assert -128 <= delta <= 127
            code[pos] = delta & 255
        else:
            code[pos:pos+2] = address.to_bytes(2, 'little')
    prg = code + bytes(16384 - len(code))
    for pos, target in [(0x3FFA, 'interrupt'), (0x3FFC, 'reset'), (0x3FFE, 'interrupt')]:
        prg[pos:pos+2] = labels[target].to_bytes(2, 'little')
    chr_data = bytearray(8192)
    for tile in range(4):
        chr_data[tile * 16:tile * 16 + 8] = bytes([255 if tile & 1 else 0]) * 8
        chr_data[tile * 16 + 8:tile * 16 + 16] = bytes([255 if tile & 2 else 0]) * 8
    return b'NES\x1a' + bytes([1, 1, 0, 0]) + bytes(8) + prg + chr_data


if __name__ == '__main__':
    output = Path(__file__).resolve().parents[1] / 'test-rom' / 'adv-test.nes'
    output.parent.mkdir(exist_ok=True)
    output.write_bytes(build_rom())
    print(f'{output}: {output.stat().st_size} bytes')
