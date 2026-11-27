#define SDL_MAIN_HANDLED
#include "key_bindings.h"
#include <cstdlib>
#include <sstream>
#include <iostream>
static void check(bool ok) { if (!ok) { std::cerr << "Key bindings check failed\n"; std::exit(1); } }
int main() {
  KeyBindings keys;
  check(keys.keys[6] == SDL_SCANCODE_Z);
  check(keys.bind(6, SDL_SCANCODE_X));
  check(keys.keys[6] == SDL_SCANCODE_X && keys.keys[7] == SDL_SCANCODE_Z);
  check(!keys.bind(6, SDL_SCANCODE_ESCAPE));
  check(!keys.bind(6, SDL_SCANCODE_LCTRL));
  check(!keys.bind(-1, SDL_SCANCODE_C));
  check(keys.bind(6, SDL_SCANCODE_C));
  std::stringstream serialized; keys.write(serialized);
  KeyBindings loaded; check(loaded.read(serialized) && loaded.keys == keys.keys);
  for (const char* invalid : {"ADV_NES_KEYS 9", "ADV_NES_KEYS 1\n82 81", "ADV_NES_KEYS 1\n82 81 80 79 229 40 27 27", "ADV_NES_KEYS 1\n82 81 80 79 229 40 999 27", "ADV_NES_KEYS 1\n82 81 80 79 229 40 29 27 trailing"}) {
    auto before = loaded.keys; std::stringstream stream(invalid);
    check(!loaded.read(stream) && loaded.keys == before);
  }
  std::cout << "Key bindings: swap, reserved keys, persistence and invalid files passed\n";
  return 0;
}
