# Desktop emulation core

The desktop application uses **FCEUmm**, via the libretro C API.

- Upstream: https://github.com/libretro/libretro-fceumm
- Snapshot: `fb919fb6fa881aaa6279b765d480220579e5c606` (retrieved 2026-11-27).
- Source: `vendor/fceumm/`, including its bundled libretro-common.
- FCEUmm copyright holders: see `vendor/fceumm/Authors` and individual files.
- License: GNU GPL version 2 or later; see `vendor/fceumm/Copying`.
- libretro-common files retain their individual license notices.
- Upstream source is vendored without modifications. `cmake/fceumm.cmake` mirrors
  its `Makefile.common`; optional NTSC filter and HD packs are disabled.
- Desktop application code is distributed under GPL-2.0-or-later (see `LICENSE`).

SDL2 2.32.6 uses the zlib license and is bundled as a separate shared library.
Windows builds also include the LLVM/MinGW runtime license notices.
The Windows ZIP includes the corresponding application and core source in
`source.zip`; the same source is available in this local project for Mac builds.
The application packages contain only the original generated test ROM.
User-supplied game files are never included in source archives or distributions.

This desktop project has no build dependency on ADV hardware firmware.
