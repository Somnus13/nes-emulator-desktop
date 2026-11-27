#pragma once
#include <SDL.h>
#include <array>
#include <istream>
#include <ostream>
#include <string>

struct KeyBindings {
  static constexpr std::array<SDL_Scancode, 8> defaults = {
    SDL_SCANCODE_UP, SDL_SCANCODE_DOWN, SDL_SCANCODE_LEFT, SDL_SCANCODE_RIGHT,
    SDL_SCANCODE_RSHIFT, SDL_SCANCODE_RETURN, SDL_SCANCODE_Z, SDL_SCANCODE_X};
  std::array<SDL_Scancode, 8> keys = defaults;
  static bool allowed(SDL_Scancode key) {
    if (key <= SDL_SCANCODE_UNKNOWN || key >= SDL_NUM_SCANCODES || !*SDL_GetScancodeName(key)) return false;
    switch (key) {
      case SDL_SCANCODE_ESCAPE: case SDL_SCANCODE_F11:
      case SDL_SCANCODE_MINUS: case SDL_SCANCODE_EQUALS:
      case SDL_SCANCODE_LCTRL: case SDL_SCANCODE_RCTRL:
      case SDL_SCANCODE_LGUI: case SDL_SCANCODE_RGUI:
      case SDL_SCANCODE_LALT: case SDL_SCANCODE_RALT: return false;
      default: return true;
    }
  }
  bool bind(int index, SDL_Scancode key) {
    if (index < 0 || index >= 8 || !allowed(key)) return false;
    // Swap conflicts so every NES button always keeps a distinct binding.
    for (int i = 0; i < 8; ++i) if (i != index && keys[i] == key) keys[i] = keys[index];
    keys[index] = key;
    return true;
  }
  bool read(std::istream& stream) {
    std::string magic; int version;
    if (!(stream >> magic >> version) || magic != "ADV_NES_KEYS" || version != 1) return false;
    auto candidate = defaults;
    for (int i = 0, value; i < 8; ++i) {
      if (!(stream >> value) || value < 0 || value >= SDL_NUM_SCANCODES) return false;
      candidate[i] = SDL_Scancode(value);
      if (!allowed(candidate[i])) return false;
      for (int j = 0; j < i; ++j) if (candidate[j] == candidate[i]) return false;
    }
    stream >> std::ws;
    if (!stream.eof()) return false;
    keys = candidate; return true;
  }
  void write(std::ostream& stream) const {
    stream << "ADV_NES_KEYS 1\n";
    for (auto key : keys) stream << int(key) << '\n';
  }
};
