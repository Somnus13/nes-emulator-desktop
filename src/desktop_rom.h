#pragma once
#include <cstddef>
#include <cstdint>
#include <cstring>
struct RomInfo { size_t requiredBytes; unsigned mapper; bool battery; };
inline const char* validateRom(const uint8_t* h, size_t headerBytes, size_t fileBytes, size_t maximum, RomInfo& info) {
  if (headerBytes < 16 || std::memcmp(h, "NES\x1a", 4)) return "Not an iNES ROM";
  if (fileBytes > maximum) return "ROM exceeds desktop size limit";
  if (h[7] & 3) return "Only NES / Famicom cartridges are supported";
  const bool nes2 = (h[7] & 12) == 8;
  auto bytes = [&](unsigned low, unsigned high, uint64_t unit) -> uint64_t {
    if (!nes2) return low * unit;
    if (high != 15) return (low | (high << 8)) * unit;
    unsigned exponent = low >> 2;
    if (exponent >= 63) return UINT64_MAX;
    uint64_t base = uint64_t(1) << exponent, factor = (low & 3) * 2 + 1;
    return base > maximum / factor ? UINT64_MAX : base * factor;
  };
  uint64_t prg = bytes(h[4], h[9] & 15, 16384), chr = bytes(h[5], h[9] >> 4, 8192);
  if (!prg) return "ROM has no PRG banks";
  if (prg > maximum || chr > maximum || prg + chr + 528 > uint64_t(maximum) + 528) return "ROM exceeds desktop size limit";
  info.requiredBytes = 16 + ((h[6] & 4) ? 512 : 0) + size_t(prg + chr);
  info.mapper = (h[6] >> 4) | (h[7] & 0xf0) | (nes2 ? (h[8] & 15) << 8 : 0);
  info.battery = h[6] & 2;
  if (fileBytes < info.requiredBytes) return "Truncated ROM file";
  return nullptr;
}
