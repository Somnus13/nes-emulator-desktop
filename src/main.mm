#ifdef __APPLE__
#import <AppKit/AppKit.h>
#import <CommonCrypto/CommonDigest.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#endif
#define SDL_MAIN_HANDLED
#include <SDL.h>
#include <SDL_syswm.h>
#include <algorithm>
#include <array>
#include <chrono>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <string>
#include <vector>
#include <fcntl.h>
#ifdef _WIN32
#include <windows.h>
#include <commdlg.h>
#include <bcrypt.h>
#include <io.h>
#include <process.h>
#include <sys/stat.h>
#define getpid _getpid
#define ADV_AUTORELEASEPOOL if (true)
#else
#include <unistd.h>
#include <mach-o/dyld.h>
#define ADV_AUTORELEASEPOOL @autoreleasepool
#endif
#include "desktop_rom.h"
#include <cstdarg>
#include "key_bindings.h"
#include <libretro.h>

namespace fs = std::filesystem;
static SDL_Window* window;
static SDL_Renderer* renderer;
static SDL_Texture* gameTexture;
static SDL_Texture* welcomeTexture;
static SDL_AudioDeviceID audioDevice;
static std::vector<uint8_t> rom;
static std::array<uint32_t, 256 * 240> pixels;
static uint8_t* sram;
static size_t sramBytes;
static std::vector<uint8_t> lastSaved;
static RomInfo romInfo = {};
static fs::path romPath, dataPath, savePath, screenshotPath, reportPath, executablePath;
static std::string pendingRom;
static std::string coreDirectory;
static bool coreLoaded, coreInitialized, smokeTest;
static unsigned smokeFrames = 1800, videoChanges;
static uint64_t lastVideoHash;
static std::array<bool, SDL_NUM_SCANCODES> held;
static KeyBindings keyBindings;
static bool bindingsOpen, bindingsWasPaused, selfTestBindings;
static int bindingCapture = -1, bindingSelected;
static SDL_Texture* bindingsTexture;
static const char* bindingNames[8] = {"上", "下", "左", "右", "Select / 选择", "Start / 开始", "A", "B"};
static std::string bindingNotice = "点击要修改的按键，再按下新按键。";
static bool inGame, paused, muted, selfTest, selfTestDrop;
static int volume = 75;
static unsigned frames, verifiedFrames, audibleSamples;
static unsigned initialSramByte;
static uint64_t nextTick, tickPeriod, lastSaveCheck, ignoreFocusUntil;
static int pendingAction;
static constexpr int kSampleRate = 48000;
enum { Open = 1, TestRom, Pause, Reset, Quit, Close, Fullscreen, Mute, Bindings, Scale1 = 20 };

static void present();
static void pump();
static void openPicker();
static void startRom(const fs::path& path);
static bool saveBattery(bool report);
static void finish(int code);
static SDL_Texture* makeWelcome(bool bindings = false);
static void refreshBindings();
static void bindingsEvent(const SDL_Event& event);

#ifdef __APPLE__
static NSString* ns(const std::string& s) { return [NSString stringWithUTF8String:s.c_str()] ?: @""; }
#endif
static void error(const std::string& detail) {
  std::cerr << "ADV NES: " << detail << '\n';
  if (selfTest) return;
  bool wasPaused = paused;
  if (audioDevice) SDL_PauseAudioDevice(audioDevice, 1);
  #ifdef __APPLE__
  NSAlert* alert = [[NSAlert alloc] init];
  alert.messageText = @"无法完成操作";
  alert.informativeText = ns(detail);
  [alert addButtonWithTitle:@"好"];
  [alert runModal];
  #else
  const auto wide = fs::u8path(detail).wstring();
  MessageBoxW(nullptr, wide.c_str(), L"ADV NES", MB_OK | MB_ICONERROR);
  #endif
  if (audioDevice) SDL_PauseAudioDevice(audioDevice, wasPaused);
  nextTick = SDL_GetPerformanceCounter() + tickPeriod;
}
static fs::path sampleRom() {
#ifdef __APPLE__
  return executablePath.parent_path().parent_path() / "Resources/adv-test.nes";
#else
  return executablePath.parent_path() / "adv-test.nes";
#endif
}
static bool inspect(const fs::path& path, RomInfo& info, std::string& message) {
  std::ifstream file(path, std::ios::binary | std::ios::ate);
  if (!file) { message = "无法打开文件：" + path.u8string(); return false; }
  const auto bytes = file.tellg();
  if (bytes < 0) { message = "无法读取文件大小"; return false; }
  uint8_t header[16] = {};
  file.seekg(0); file.read(reinterpret_cast<char*>(header), 16);
  const char* invalid = validateRom(header, file.gcount(), size_t(bytes), 64 * 1024 * 1024, info);
  if (invalid) { message = invalid; return false; }
  return true;
}
static void releaseButtons() {
  held.fill(false);
}
static bool saveBattery(bool report) {
  if (!inGame || !sram || !sramBytes) return true;
  if (lastSaved.size() == sramBytes && !memcmp(lastSaved.data(), sram, sramBytes)) return true;
  fs::path temporary = savePath; temporary += ".tmp";
#ifdef _WIN32
  int fd = ::_wopen(temporary.c_str(), _O_WRONLY | _O_CREAT | _O_TRUNC | _O_BINARY, _S_IREAD | _S_IWRITE);
#else
  int fd = ::open(temporary.c_str(), O_WRONLY | O_CREAT | O_TRUNC, 0600);
#endif
  bool ok = fd >= 0;
  size_t written = 0;
  while (ok && written < sramBytes) {
#ifdef _WIN32
    int count = ::_write(fd, sram + written, unsigned(sramBytes - written));
#else
    ssize_t count = ::write(fd, sram + written, sramBytes - written);
#endif
    if (count <= 0) ok = false; else written += size_t(count);
  }
  if (fd >= 0) {
#ifdef _WIN32
    if (::_commit(fd)) ok = false;
    if (::_close(fd)) ok = false;
#else
    if (::fsync(fd)) ok = false;
    if (::close(fd)) ok = false;
#endif
  }
#ifdef _WIN32
  if (ok && !MoveFileExW(temporary.c_str(), savePath.c_str(), MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH)) ok = false;
#else
  if (ok && ::rename(temporary.c_str(), savePath.c_str())) ok = false;
#endif
  if (ok) lastSaved.assign(sram, sram + sramBytes);
  else if (report) error("电池存档写入失败，原存档已保留：\n" + savePath.u8string());
  return ok;
}
static void setTitle() {
  std::string name = inGame ? romPath.filename().u8string() : "ADV NES";
  if (paused) name += " · 已暂停";
  if (muted) name += " · 静音";
  SDL_SetWindowTitle(window, (name + " — ADV NES").c_str());
}
static void setPause(bool value) {
  paused = value;
  releaseButtons();
  if (audioDevice) { SDL_ClearQueuedAudio(audioDevice); SDL_PauseAudioDevice(audioDevice, value); }
  nextTick = SDL_GetPerformanceCounter() + tickPeriod;
  setTitle();
}
static void relaunch(const fs::path& path) {
  if (!saveBattery(true)) return;
  std::string exe = executablePath.u8string(), arg = path.u8string(), data = dataPath.u8string();
  std::vector<char*> args = {exe.data(), const_cast<char*>("--data-dir"), data.data()};
  if (!path.empty()) { args.push_back(const_cast<char*>("--rom")); args.push_back(arg.data()); }
  args.push_back(nullptr);
  // Keep cartridge switches isolated and preserve existing launch behavior.
#ifdef _WIN32
  // Use the documented CRT quoting rules for spaces and trailing backslashes.
  auto quote = [](const std::wstring& value) {
    std::wstring out(1, L'"'); size_t slashes = 0;
    for (wchar_t c : value) {
      if (c == L'\\') { ++slashes; continue; }
      if (c == L'"') { out.append(slashes * 2 + 1, L'\\'); out += c; }
      else { out.append(slashes, L'\\'); out += c; }
      slashes = 0;
    }
    out.append(slashes * 2, L'\\'); out += L'"'; return out;
  };
  std::wstring command;
  for (size_t i = 0; args[i]; ++i) {
    if (i) command += L' ';
    command += quote(fs::u8path(args[i]).wstring());
  }
  STARTUPINFOW startup = {}; startup.cb = sizeof(startup);
  PROCESS_INFORMATION process = {};
  if (CreateProcessW(executablePath.c_str(), command.data(), nullptr, nullptr, FALSE, 0,
                     nullptr, nullptr, &startup, &process)) {
    CloseHandle(process.hThread); CloseHandle(process.hProcess); std::exit(0);
  }
#else
  ::execv(exe.c_str(), args.data());
#endif
  error("无法重新打开客户端：" + std::string(strerror(errno)));
}
static void openPath(const fs::path& path) {
  RomInfo info = {}; std::string message;
  if (!inspect(path, info, message)) { error(message); return; }
  if (inGame) relaunch(path); else pendingRom = path.u8string();
}
static void openPicker() {
  bool wasPaused = paused;
  if (inGame) setPause(true);
  #ifdef __APPLE__
  NSOpenPanel* panel = [NSOpenPanel openPanel];
  panel.title = @"打开 NES 游戏";
  panel.allowedContentTypes = @[[UTType typeWithFilenameExtension:@"nes"] ?: UTTypeData];
  panel.allowsMultipleSelection = NO;
  panel.canChooseDirectories = NO;
  if ([panel runModal] == NSModalResponseOK) openPath(panel.URL.fileSystemRepresentation);
  #else
  wchar_t filename[32768] = {};
  OPENFILENAMEW panel = {}; panel.lStructSize = sizeof(panel);
  SDL_SysWMinfo wm = {}; SDL_VERSION(&wm.version);
  if (SDL_GetWindowWMInfo(window, &wm)) panel.hwndOwner = wm.info.win.window;
  panel.lpstrFilter = L"NES games (*.nes)\0*.nes\0All files (*.*)\0*.*\0";
  panel.lpstrFile = filename; panel.nMaxFile = 32768;
  panel.Flags = OFN_FILEMUSTEXIST | OFN_PATHMUSTEXIST | OFN_NOCHANGEDIR;
  if (GetOpenFileNameW(&panel)) openPath(fs::path(filename));
  #endif
  ignoreFocusUntil = SDL_GetTicks64() + 300;
  if (inGame) setPause(wasPaused);
}

#ifdef __APPLE__
@interface Actions : NSObject
- (void)perform:(NSMenuItem*)sender;
@end
@implementation Actions
- (void)perform:(NSMenuItem*)sender { pendingAction = int(sender.tag); }
@end
static Actions* actions;
static void menuItem(NSMenu* menu, NSString* title, NSString* key, int action,
                     NSEventModifierFlags modifiers = NSEventModifierFlagCommand) {
  NSMenuItem* item = [[NSMenuItem alloc] initWithTitle:title action:@selector(perform:) keyEquivalent:key];
  item.target = actions; item.tag = action; item.keyEquivalentModifierMask = modifiers;
  [menu addItem:item];
}
static void createMenus() {
  actions = [Actions new];
  NSMenu* bar = [NSMenu new];
  for (NSString* title in @[@"ADV NES", @"文件", @"游戏", @"设置", @"窗口"]) {
    NSMenuItem* root = [[NSMenuItem alloc] initWithTitle:title action:nil keyEquivalent:@""];
    NSMenu* menu = [[NSMenu alloc] initWithTitle:title]; root.submenu = menu; [bar addItem:root];
    if ([title isEqualToString:@"ADV NES"]) menuItem(menu, @"退出 ADV NES", @"q", Quit);
    if ([title isEqualToString:@"文件"]) {
      menuItem(menu, @"打开游戏…", @"o", Open);
      menuItem(menu, @"打开内置测试游戏", @"t", TestRom);
      [menu addItem:[NSMenuItem separatorItem]];
      menuItem(menu, @"关闭游戏", @"w", Close);
    }
    if ([title isEqualToString:@"游戏"]) {
      menuItem(menu, @"暂停 / 继续", @"p", Pause);
      menuItem(menu, @"重新开始", @"r", Reset);
      menuItem(menu, @"静音 / 恢复声音", @"m", Mute, NSEventModifierFlagCommand | NSEventModifierFlagOption);
    }
    if ([title isEqualToString:@"设置"]) menuItem(menu, @"键位绑定…", @",", Bindings);
    if ([title isEqualToString:@"窗口"]) {
      for (int i = 1; i <= 4; ++i)
        menuItem(menu, [NSString stringWithFormat:@"%d 倍像素大小", i], [NSString stringWithFormat:@"%d", i], Scale1 + i - 1);
      menuItem(menu, @"切换全屏", @"f", Fullscreen, NSEventModifierFlagCommand | NSEventModifierFlagControl);
    }
  }
  NSApp.mainMenu = bar;
}

static SDL_Texture* makeWelcome(bool bindings) {
  const int width = 768, height = 600;
  const int density = 2;
  NSBitmapImageRep* bitmap = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:nullptr
      pixelsWide:width*density pixelsHigh:height*density bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES
      isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:width*density*4 bitsPerPixel:32];
  [NSGraphicsContext saveGraphicsState];
  NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:bitmap];
  NSAffineTransform* transform = [NSAffineTransform transform];
  [transform scaleBy:density]; [transform concat];
  auto box = [&](CGFloat x, CGFloat y, CGFloat w, CGFloat h, NSColor* color, CGFloat radius) {
    [color setFill]; [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(x, height-y-h, w, h)
        xRadius:radius yRadius:radius] fill];
  };
  auto text = [&](CGFloat x, CGFloat y, NSString* value, CGFloat size, NSFontWeight weight, NSColor* color) {
    [value drawAtPoint:NSMakePoint(x, height-y-size-6) withAttributes:@{
      NSFontAttributeName:[NSFont systemFontOfSize:size weight:weight], NSForegroundColorAttributeName:color}];
  };
  NSColor* ink = [NSColor colorWithWhite:0.12 alpha:1];
  NSColor* mutedInk = [NSColor colorWithWhite:0.45 alpha:1];
  NSColor* green = [NSColor colorWithRed:0.13 green:0.36 blue:0.28 alpha:1];
  if (bindings) {
    box(0, 0, width, height, [NSColor colorWithRed:0.96 green:0.96 blue:0.94 alpha:1], 0);
    text(64, 30, @"设置 / 控制器", 15, NSFontWeightSemibold, green);
    text(64, 72, @"键位绑定", 34, NSFontWeightSemibold, ink);
    text(64, 130, ns(bindingNotice), 17, NSFontWeightRegular, mutedInk);
    for (int i = 0; i < 8; ++i) {
      int x = i < 4 ? 64 : 400, y = 180 + (i % 4) * 68;
      bool active = i == bindingCapture;
      box(x, y, 304, 56, active ? green : NSColor.whiteColor, 9);
      NSColor* color = active ? NSColor.whiteColor : ink;
      text(x + 16, y + 15, ns(bindingNames[i]), 17, NSFontWeightMedium, color);
      std::string key = active ? "按键…" : SDL_GetScancodeName(keyBindings.keys[i]);
      text(x + 174, y + 16, ns(key), 15, NSFontWeightRegular, color);
      if (i == bindingSelected && bindingCapture < 0)
        box(x, y + 53, 304, 3, green, 0);
    }
    text(64, 466, @"重复按键会交换绑定；Esc 取消录入或返回。更改自动保存。", 15, NSFontWeightRegular, mutedInk);
    box(64, 520, 200, 48, NSColor.whiteColor, 9);
    text(90, 531, @"恢复默认", 18, NSFontWeightMedium, ink);
    box(528, 520, 176, 48, green, 9);
    text(594, 531, @"完成", 18, NSFontWeightMedium, NSColor.whiteColor);
  } else {
  box(0, 0, width, height, [NSColor colorWithRed:0.96 green:0.96 blue:0.94 alpha:1], 0);
  text(64, 42, @"ADV  /  NES", 15, NSFontWeightSemibold, green);
  text(64, 118, @"把熟悉的游戏，\n带回屏幕。", 42, NSFontWeightSemibold, ink);
  text(64, 246, @"打开本地 .nes 文件，或把游戏直接拖进窗口。", 19, NSFontWeightRegular, mutedInk);
  box(64, 320, 640, 64, green, 12);
  text(92, 336, @"打开游戏", 21, NSFontWeightMedium, NSColor.whiteColor);
  text(628, 337, @"⌘ O", 20, NSFontWeightRegular, NSColor.whiteColor);
  text(64, 414, @"首次使用？菜单「文件」里有内置测试游戏。", 16, NSFontWeightRegular, mutedInk);
  box(64, 475, 640, 1, [NSColor colorWithWhite:0.83 alpha:1], 0);
  text(64, 501, @"默认：方向键移动    Z / X 动作    Enter 开始    右 Shift 选择", 15, NSFontWeightRegular, ink);
  text(64, 534, @"设置 → 键位绑定，可自定义游戏按键。", 15, NSFontWeightRegular, mutedInk);
  }
  [NSGraphicsContext restoreGraphicsState];
  SDL_Texture* texture = SDL_CreateTexture(renderer, SDL_PIXELFORMAT_RGBA32, SDL_TEXTUREACCESS_STATIC, width*density, height*density);
  SDL_UpdateTexture(texture, nullptr, bitmap.bitmapData, int(bitmap.bytesPerRow));
  return texture;
}
#else
#include "windows_ui.inc"
#endif
static void present() {
  SDL_SetRenderDrawColor(renderer, 8, 9, 11, 255); SDL_RenderClear(renderer);
  if (bindingsOpen) {
    if (bindingsTexture) SDL_RenderCopy(renderer, bindingsTexture, nullptr, nullptr);
  } else if (inGame) {
    int w, h; SDL_GetRendererOutputSize(renderer, &w, &h);
    int scale = std::max(1, std::min(w / 256, h / 240));
    SDL_Rect area{(w - 256 * scale) / 2, (h - 240 * scale) / 2, 256 * scale, 240 * scale};
    // For windows smaller than native resolution, fit without cropping.
    if (w < 256 || h < 240) {
      double fit = std::min(w / 256.0, h / 240.0);
      area = {int((w - 256*fit)/2), int((h - 240*fit)/2), int(256*fit), int(240*fit)};
    }
    SDL_RenderCopy(renderer, gameTexture, nullptr, &area);
    if (paused) {
      SDL_SetRenderDrawBlendMode(renderer, SDL_BLENDMODE_BLEND);
      SDL_SetRenderDrawColor(renderer, 0, 0, 0, 110); SDL_RenderFillRect(renderer, &area);
      SDL_SetRenderDrawColor(renderer, 255, 255, 255, 230);
      SDL_Rect a{w/2-20, h/2-26, 12, 52}, b{w/2+8,h/2-26,12,52};
      SDL_RenderFillRect(renderer, &a); SDL_RenderFillRect(renderer, &b);
    }
  } else if (welcomeTexture) SDL_RenderCopy(renderer, welcomeTexture, nullptr, nullptr);
  SDL_RenderPresent(renderer);
}

static void finish(int code) {
  if (!saveBattery(true) && !selfTest) return;
  if (coreLoaded) { retro_unload_game(); coreLoaded = false; sram = nullptr; sramBytes = 0; }
  if (coreInitialized) { retro_deinit(); coreInitialized = false; }
  if (audioDevice) SDL_CloseAudioDevice(audioDevice);
  SDL_Quit(); std::exit(code);
}
static void refreshBindings() {
  if (bindingsTexture) { SDL_DestroyTexture(bindingsTexture); bindingsTexture = nullptr; }
  if (!selfTest && bindingsOpen) bindingsTexture = makeWelcome(true);
}
static bool persistBindings() {
  fs::path path = dataPath / "key-bindings.cfg", temporary = path; temporary += ".tmp";
  std::ofstream file(temporary, std::ios::binary | std::ios::trunc);
  keyBindings.write(file); file.flush(); bool ok = bool(file); file.close(); ok = ok && !file.fail();
#ifdef _WIN32
  if (ok) ok = MoveFileExW(temporary.c_str(), path.c_str(), MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH);
#else
  if (ok) ok = ::rename(temporary.c_str(), path.c_str()) == 0;
#endif
  if (!ok) { std::error_code ec; fs::remove(temporary, ec); error("无法保存键位设置，请检查存档目录是否可写。"); }
  return ok;
}
static void editBinding(int index, SDL_Scancode key, bool reset = false) {
  KeyBindings previous = keyBindings;
  if (reset) keyBindings.keys = KeyBindings::defaults;
  else if (!keyBindings.bind(index, key)) {
    bindingNotice = "此按键为系统功能保留，请选择其他按键。"; refreshBindings(); return;
  }
  if (!persistBindings()) keyBindings = previous;
  bindingCapture = -1; releaseButtons();
  bindingNotice = "点击要修改的按键，再按下新按键。";
  refreshBindings();
}
static void closeBindings() {
  bindingsOpen = false; bindingCapture = -1; releaseButtons(); refreshBindings();
  ignoreFocusUntil = SDL_GetTicks64() + 300;
  if (inGame) setPause(bindingsWasPaused);
}
static void bindingsEvent(const SDL_Event& event) {
  if (event.type == SDL_MOUSEBUTTONUP && event.button.button == SDL_BUTTON_LEFT) {
    int w, h; SDL_GetWindowSize(window, &w, &h);
    double x = event.button.x * 768.0 / w, y = event.button.y * 600.0 / h;
    if (y >= 520 && y <= 568) {
      if (x >= 64 && x <= 264) editBinding(0, SDL_SCANCODE_UNKNOWN, true);
      else if (x >= 528 && x <= 704) closeBindings();
    }
    for (int i = 0; i < 8; ++i) {
      int left = i < 4 ? 64 : 400, top = 180 + (i % 4) * 68;
      if (x >= left && x <= left + 304 && y >= top && y <= top + 56) {
        bindingCapture = bindingSelected = i;
        bindingNotice = "请按下新按键；Esc 取消本次录入。"; refreshBindings(); break;
      }
    }
  } else if (event.type == SDL_KEYDOWN && !event.key.repeat) {
    SDL_Scancode key = event.key.keysym.scancode;
    if (key == SDL_SCANCODE_ESCAPE) {
      if (bindingCapture >= 0) { bindingCapture = -1; bindingNotice = "已取消录入。选择按键继续，Esc 返回。"; refreshBindings(); }
      else closeBindings();
    } else if (bindingCapture >= 0) {
      if (event.key.keysym.mod & (KMOD_CTRL | KMOD_GUI | KMOD_ALT)) {
        bindingNotice = "请选择单个游戏按键，Ctrl / Command / Alt 用于菜单快捷键。"; refreshBindings();
      } else editBinding(bindingCapture, key);
    } else if (key == SDL_SCANCODE_RETURN || key == SDL_SCANCODE_SPACE) {
      bindingCapture = bindingSelected; bindingNotice = "请按下新按键；Esc 取消本次录入。"; refreshBindings();
    } else if (key == SDL_SCANCODE_TAB || key == SDL_SCANCODE_DOWN || key == SDL_SCANCODE_UP) {
      bindingSelected = (bindingSelected + (key == SDL_SCANCODE_UP ? 7 : 1)) % 8; refreshBindings();
    }
  }
}
static void handleAction(int action) {
  if (bindingsOpen && action != Quit && action != Bindings) return;
  switch (action) {
    case Bindings:
      if (!bindingsOpen) {
        bindingsWasPaused = paused; if (inGame) setPause(true); else releaseButtons();
        bindingsOpen = true; bindingCapture = -1; bindingSelected = 0;
        bindingNotice = "点击要修改的按键，再按下新按键。"; refreshBindings();
      }
      break;
    case Open: openPicker(); break;
    case TestRom: openPath(sampleRom()); break;
    case Pause: if (inGame) setPause(!paused); break;
    case Reset: if (inGame) relaunch(romPath); break;
    case Close: if (inGame) relaunch({}); break;
    case Quit: finish(0); break;
    case Fullscreen:
      SDL_SetWindowFullscreen(window, SDL_GetWindowFlags(window) & SDL_WINDOW_FULLSCREEN_DESKTOP ? 0 : SDL_WINDOW_FULLSCREEN_DESKTOP); break;
    case Mute: muted = !muted; if (audioDevice) SDL_ClearQueuedAudio(audioDevice); setTitle(); break;
    default:
      if (action >= Scale1 && action < Scale1 + 4) {
        int scale = action - Scale1 + 1;
        SDL_SetWindowFullscreen(window, 0); SDL_SetWindowSize(window, 256 * scale, 240 * scale);
      }
  }
}
static void pump() {
  SDL_Event e;
  while (SDL_PollEvent(&e)) {
#ifdef _WIN32
    if (e.type == SDL_SYSWMEVENT && e.syswm.msg->msg.win.msg == WM_COMMAND)
      pendingAction = LOWORD(e.syswm.msg->msg.win.wParam);
#endif
    if (bindingsOpen && e.type != SDL_QUIT) {
      if (e.type == SDL_DROPFILE) SDL_free(e.drop.file);
      if (e.type == SDL_WINDOWEVENT && e.window.event == SDL_WINDOWEVENT_FOCUS_LOST) {
        releaseButtons(); bindingCapture = -1; refreshBindings();
      }
      bindingsEvent(e); continue;
    }
    if (e.type == SDL_QUIT) handleAction(Quit);
    else if (e.type == SDL_DROPFILE) {
      std::string path = e.drop.file; SDL_free(e.drop.file); openPath(fs::u8path(path));
    } else if (e.type == SDL_WINDOWEVENT && e.window.event == SDL_WINDOWEVENT_FOCUS_LOST) {
      releaseButtons();
      if (inGame && !selfTest && SDL_GetTicks64() > ignoreFocusUntil) setPause(true);
    } else if (e.type == SDL_MOUSEBUTTONUP && !inGame) {
      int w,h; SDL_GetWindowSize(window,&w,&h);
      double x = e.button.x * 768.0 / w, y = e.button.y * 600.0 / h;
      if (x >= 64 && x <= 704 && y >= 320 && y <= 384) openPicker();
    } else if (e.type == SDL_KEYDOWN || e.type == SDL_KEYUP) {
      bool down = e.type == SDL_KEYDOWN;
      if (unsigned(e.key.keysym.scancode) < SDL_NUM_SCANCODES) held[e.key.keysym.scancode] = down;
      if (down && !e.key.repeat) {
        const auto key = e.key.keysym.sym;
        #ifdef _WIN32
        const bool command = e.key.keysym.mod & KMOD_CTRL;
#else
        const bool command = e.key.keysym.mod & KMOD_GUI;
#endif
        if (command && key == SDLK_COMMA) pendingAction = Bindings;
        else if (command && key == SDLK_o) pendingAction = Open;
        else if (command && key == SDLK_t) pendingAction = TestRom;
        else if (key == SDLK_F11) pendingAction = Fullscreen;
        else if (command && key == SDLK_m) pendingAction = Mute;
        else if (command && key >= SDLK_1 && key <= SDLK_4) pendingAction = Scale1 + int(key - SDLK_1);
        else if (command && key == SDLK_q) pendingAction = Quit;
        else if (command && key == SDLK_w) pendingAction = Close;
        else if (command && key == SDLK_p) pendingAction = Pause;
        else if (command && key == SDLK_r) pendingAction = Reset;
        else if (key == SDLK_ESCAPE && inGame) pendingAction = Pause;
        else if (key == SDLK_MINUS) volume = std::max(0, volume - 5);
        else if (key == SDLK_EQUALS) volume = std::min(100, volume + 5);
      }
    }
  }
  if (pendingAction) { int action = pendingAction; pendingAction = 0; handleAction(action); }
}
// Exercise the same SDL mouse/key route as the visible bindings panel.
static void checkBindingsUI() {
  auto check = [](bool ok) { if (!ok) { std::cerr << "Bindings UI check failed\n"; std::exit(7); } };
  auto click = [](int x, int y) {
    SDL_Event event = {}; event.type = SDL_MOUSEBUTTONUP; event.button.button = SDL_BUTTON_LEFT;
    event.button.x = x; event.button.y = y; SDL_PushEvent(&event); pump();
  };
  auto key = [](SDL_Scancode code) {
    SDL_Event event = {}; event.type = SDL_KEYDOWN; event.key.keysym.scancode = code;
    event.key.keysym.sym = SDL_GetKeyFromScancode(code); SDL_PushEvent(&event); pump();
  };
  handleAction(Bindings); check(bindingsOpen);
  click(450, 340); check(bindingCapture == 6);
  key(SDL_SCANCODE_X); check(keyBindings.keys[6] == SDL_SCANCODE_X && keyBindings.keys[7] == SDL_SCANCODE_Z);
  click(450, 340); key(SDL_SCANCODE_F11); check(bindingCapture == 6);
  key(SDL_SCANCODE_ESCAPE); check(bindingCapture < 0 && bindingsOpen);
  key(SDL_SCANCODE_ESCAPE); check(!bindingsOpen);
  handleAction(Bindings); click(100, 540); check(keyBindings.keys == KeyBindings::defaults);
  click(450, 340); key(SDL_SCANCODE_C); click(600, 540);
  check(!bindingsOpen && keyBindings.keys[6] == SDL_SCANCODE_C);
}
static void injectA(bool down) {
  SDL_Event e = {}; e.type = down ? SDL_KEYDOWN : SDL_KEYUP;
  e.key.keysym.scancode = keyBindings.keys[6]; e.key.keysym.sym = SDL_GetKeyFromScancode(keyBindings.keys[6]); SDL_PushEvent(&e);
}
static void writeReport(bool saved) {
  if (reportPath.empty()) return;
  std::ofstream out(reportPath);
  out << "{\"frames\":" << frames << ",\"verified_frames\":" << verifiedFrames
      << ",\"audible_samples\":" << audibleSamples << ",\"mapper\":" << romInfo.mapper
      << ",\"video_changes\":" << videoChanges << ",\"save_bytes\":" << sramBytes
      << ",\"a_scancode\":" << int(keyBindings.keys[6])
      << ",\"initial_sram_byte\":" << initialSramByte << ",\"saved\":" << (saved ? "true" : "false") << "}\n";
}
static void coreLog(enum retro_log_level level, const char* format, ...) {
  if (level < RETRO_LOG_WARN) return;
  va_list args; va_start(args, format); vfprintf(stderr, format, args); va_end(args);
}
static bool coreEnvironment(unsigned command, void* data) {
  switch (command) {
    case RETRO_ENVIRONMENT_SET_PIXEL_FORMAT:
      return *static_cast<retro_pixel_format*>(data) == RETRO_PIXEL_FORMAT_XRGB8888;
    case RETRO_ENVIRONMENT_GET_SYSTEM_DIRECTORY:
    case RETRO_ENVIRONMENT_GET_SAVE_DIRECTORY:
      *static_cast<const char**>(data) = coreDirectory.c_str(); return true;
    case RETRO_ENVIRONMENT_GET_LOG_INTERFACE:
      static_cast<retro_log_callback*>(data)->log = coreLog; return true;
    case RETRO_ENVIRONMENT_GET_CORE_OPTIONS_VERSION:
      *static_cast<unsigned*>(data) = 0; return true;
    case RETRO_ENVIRONMENT_GET_VARIABLE_UPDATE:
      *static_cast<bool*>(data) = false; return true;
    case RETRO_ENVIRONMENT_GET_VARIABLE: {
      auto* variable = static_cast<retro_variable*>(data);
      const std::string key = variable->key;
      variable->value = nullptr;
      if (key == "fceumm_sndrate_hint") variable->value = "48KHz";
      else if (key == "fceumm_region") variable->value = "Auto";
      else if (key == "fceumm_palette") variable->value = "default";
      else if (key.rfind("fceumm_overscan_", 0) == 0) variable->value = "0";
      return variable->value != nullptr;
    }
    case RETRO_ENVIRONMENT_GET_CAN_DUPE:
      *static_cast<bool*>(data) = true; return true;
    case RETRO_ENVIRONMENT_SET_VARIABLES:
    case RETRO_ENVIRONMENT_SET_INPUT_DESCRIPTORS:
    case RETRO_ENVIRONMENT_SET_CONTROLLER_INFO:
    case RETRO_ENVIRONMENT_SET_SUPPORT_ACHIEVEMENTS:
    case RETRO_ENVIRONMENT_SET_PERFORMANCE_LEVEL:
      return true;
    default: return false;
  }
}
static void coreInputPoll() {}
static int16_t coreInput(unsigned port, unsigned device, unsigned, unsigned id) {
  if (port || device != RETRO_DEVICE_JOYPAD || bindingsOpen || paused) return 0;
  const unsigned buttons[8] = {RETRO_DEVICE_ID_JOYPAD_UP, RETRO_DEVICE_ID_JOYPAD_DOWN,
    RETRO_DEVICE_ID_JOYPAD_LEFT, RETRO_DEVICE_ID_JOYPAD_RIGHT, RETRO_DEVICE_ID_JOYPAD_SELECT,
    RETRO_DEVICE_ID_JOYPAD_START, RETRO_DEVICE_ID_JOYPAD_A, RETRO_DEVICE_ID_JOYPAD_B};
  for (int i = 0; i < 8; ++i) if (id == buttons[i]) return held[keyBindings.keys[i]];
  return 0;
}
static size_t coreAudio(const int16_t* data, size_t count) {
  // SDL owns its queued copy after this callback; libretro's buffer is borrowed.
  std::array<int16_t, 4096> mixed;
  size_t offset = 0;
  while (offset < count * 2) {
    size_t length = std::min(mixed.size(), count * 2 - offset);
    for (size_t i = 0; i < length; ++i) {
      int16_t sample = data[offset+i];
      if (selfTest && (smokeTest || (frames > 200 && frames < 235)) && sample) ++audibleSamples;
      mixed[i] = muted ? 0 : int16_t(int(sample) * volume / 100);
    }
    if (audioDevice && SDL_GetQueuedAudioSize(audioDevice) < kSampleRate * 4 / 10)
      SDL_QueueAudio(audioDevice, mixed.data(), Uint32(length * sizeof(int16_t)));
    offset += length;
  }
  return count;
}
static void coreAudioSample(int16_t left, int16_t right) { int16_t samples[2] = {left,right}; coreAudio(samples,1); }
static void coreVideo(const void* data, unsigned width, unsigned height, size_t pitch) {
  if (!data) return;
  if (width != 256 || height != 240 || pitch < width * 4) {
    std::cerr << "Unexpected core frame dimensions\n"; std::exit(8);
  }
  for (unsigned y = 0; y < height; ++y) {
    const uint32_t* row = reinterpret_cast<const uint32_t*>(static_cast<const uint8_t*>(data) + y*pitch);
    for (unsigned x = 0; x < width; ++x) pixels[y*256+x] = row[x] | 0xff000000;
  }
  SDL_UpdateTexture(gameTexture, nullptr, pixels.data(), 256*4); present();
  if (smokeTest) {
    uint64_t hash = 1469598103934665603ULL;
    for (auto pixel : pixels) { hash ^= pixel; hash *= 1099511628211ULL; }
    if (lastVideoHash && hash != lastVideoHash) ++videoChanges;
    lastVideoHash = hash;
  }
  if (selfTest && !smokeTest && (frames == 179 || frames == 239 || frames == 299)) {
    const uint32_t colors[4] = {pixels[0], pixels[8], pixels[16], pixels[24]};
    bool white = (colors[0] & 0xffffff) > 0xeeeeee;
    if (white != (frames == 239) || colors[1] == colors[2] || colors[2] == colors[3]) {
      std::cerr << "Test ROM palette/input mismatch at frame " << frames << '\n'; std::exit(3);
    }
    for (int y = 0; y < 240; ++y) for (int x = 0; x < 256; ++x)
      if (pixels[y*256+x] != colors[(x/8)%4]) { std::cerr << "Frame mismatch at " << frames << '\n'; std::exit(3); }
    ++verifiedFrames;
  }
}
static void endSelfTest() {
  if (!screenshotPath.empty()) {
    SDL_Surface* image = SDL_CreateRGBSurfaceWithFormatFrom(pixels.data(),256,240,32,256*4,SDL_PIXELFORMAT_ARGB8888);
    if (!image || SDL_SaveBMP(image,screenshotPath.u8string().c_str())) std::exit(4);
    SDL_FreeSurface(image);
  }
  if (!smokeTest && romInfo.battery && sramBytes) sram[0] = 0x5a;
  bool saved = saveBattery(false); writeReport(saved);
  finish(saved && (smokeTest ? videoChanges > 0 : (verifiedFrames == 3 && audibleSamples > 0)) ? 0 : 5);
}

static void startRom(const fs::path& path) {
  std::string message;
  if (!inspect(path,romInfo,message)) { error(message); return; }
  std::ifstream file(path,std::ios::binary|std::ios::ate);
  size_t size=size_t(file.tellg()); rom.resize(size); file.seekg(0);
  if (!file.read(reinterpret_cast<char*>(rom.data()),size)) { error("ROM 读取失败");rom.clear();return; }
  unsigned char digest[32];
#ifdef _WIN32
  if (!BCRYPT_SUCCESS(BCryptHash(BCRYPT_SHA256_ALG_HANDLE, nullptr, 0, rom.data(), ULONG(rom.size()), digest, sizeof(digest)))) {
    error("Cannot hash ROM"); return;
  }
#else
  CC_SHA256(rom.data(),CC_LONG(rom.size()),digest);
#endif
  char hash[17];for(int i=0;i<8;++i)snprintf(hash+i*2,3,"%02x",digest[i]);
  savePath=dataPath/(std::string(hash)+".sav"); coreDirectory=dataPath.u8string();
  romPath=fs::absolute(path);
  inGame=true;
  ignoreFocusUntil = SDL_GetTicks64() + 500;
  SDL_SetWindowSize(window,768,720);
  SDL_SetWindowPosition(window,SDL_WINDOWPOS_CENTERED,SDL_WINDOWPOS_CENTERED);setTitle();
  retro_set_environment(coreEnvironment); retro_set_video_refresh(coreVideo);
  retro_set_audio_sample(coreAudioSample); retro_set_audio_sample_batch(coreAudio);
  retro_set_input_poll(coreInputPoll); retro_set_input_state(coreInput);
  retro_init(); coreInitialized = true;
  std::string filename = romPath.u8string();
  retro_game_info game = {filename.c_str(), rom.data(), rom.size(), nullptr};
  if (!retro_load_game(&game)) {
    error("FCEUmm 无法加载这个游戏，可能是未支持的 Mapper 或文件格式错误。");
    if (selfTest) std::exit(2);
    inGame = false; retro_deinit(); coreInitialized = false;
    SDL_SetWindowSize(window,768,600); setTitle(); return;
  }
  coreLoaded = true;
  retro_set_controller_port_device(0, RETRO_DEVICE_JOYPAD);
  sram = static_cast<uint8_t*>(retro_get_memory_data(RETRO_MEMORY_SAVE_RAM));
  sramBytes = retro_get_memory_size(RETRO_MEMORY_SAVE_RAM);
  if (sram && sramBytes) {
    lastSaved.assign(sram, sram + sramBytes);
    std::ifstream saved(savePath, std::ios::binary | std::ios::ate);
    if (saved) {
      size_t length = size_t(saved.tellg()); saved.seekg(0);
      // Preserve earlier 8 KiB Nofrendo SRAM files even when a new board has more RAM.
      if (length > sramBytes) { error("电池存档大于核心提供的空间，已保留原文件。"); finish(2); }
      std::vector<uint8_t> restored(length);
      if (length && !saved.read(reinterpret_cast<char*>(restored.data()), length)) { error("无法读取电池存档。"); finish(2); }
      if (length) memcpy(sram, restored.data(), length);
    }
    initialSramByte = sram[0]; lastSaved.assign(sram, sram + sramBytes);
  }
  retro_system_av_info av = {}; retro_get_system_av_info(&av);
  if (av.timing.fps < 40 || av.timing.fps > 70 || av.timing.sample_rate != kSampleRate) {
    error("核心返回了无法处理的音视频参数。"); finish(2);
  }
  tickPeriod = uint64_t(SDL_GetPerformanceFrequency() / av.timing.fps);
  nextTick = SDL_GetPerformanceCounter();
  SDL_AudioSpec wanted = {}, obtained = {};
  wanted.freq=kSampleRate; wanted.format=AUDIO_S16SYS; wanted.channels=2; wanted.samples=1024;
  audioDevice=SDL_OpenAudioDevice(nullptr,0,&wanted,&obtained,0);
  if (audioDevice) SDL_PauseAudioDevice(audioDevice,0);
  else std::cerr << "Audio unavailable: " << SDL_GetError() << '\n';
  while (true) {
    ADV_AUTORELEASEPOOL {
      pump();
      if (paused) { present(); SDL_Delay(10); continue; }
      if (!selfTest && SDL_GetPerformanceCounter() < nextTick) { SDL_Delay(1); continue; }
      ++frames;
      if (selfTestBindings && frames == 100) {
        handleAction(Bindings); if (!bindingsOpen || !paused) std::exit(7);
        closeBindings(); if (paused) std::exit(7);
        setPause(true); handleAction(Bindings); closeBindings(); if (!paused) std::exit(7); setPause(false);
      }
      if (selfTest && !smokeTest && frames == 180) injectA(true);
      if (selfTest && !smokeTest && frames == 240) injectA(false);
      if (smokeTest && frames % 180 == 0) {
        SDL_Event e = {}; e.type = SDL_KEYDOWN; e.key.keysym.scancode = keyBindings.keys[5];
        SDL_PushEvent(&e);
      }
      if (smokeTest && frames % 180 == 30) held.fill(false);
      pump(); if (paused) { --frames; continue; }
      retro_run();
      if (selfTest && frames >= (smokeTest ? smokeFrames : 299)) endSelfTest();
      if (!selfTest) {
        if (SDL_GetTicks64() - lastSaveCheck > 10000) { saveBattery(false); lastSaveCheck = SDL_GetTicks64(); }
        nextTick += tickPeriod;
        uint64_t now = SDL_GetPerformanceCounter(); if (now > nextTick + tickPeriod * 3) nextTick = now;
      }
    }
  }
}
int desktopMain(int argc,char* argv[]) {
  ADV_AUTORELEASEPOOL {
#ifdef _WIN32
    std::vector<wchar_t> executable(32768);
    DWORD length = GetModuleFileNameW(nullptr, executable.data(), DWORD(executable.size()));
    if (!length || length >= executable.size()) return 1;
    executablePath = fs::path(executable.data());
#else
    uint32_t length=0;_NSGetExecutablePath(nullptr,&length);std::vector<char> executable(length);
    _NSGetExecutablePath(executable.data(),&length);executablePath=fs::weakly_canonical(executable.data());
#endif
    std::string initial;
    for(int i=1;i<argc;++i) {
      std::string arg=argv[i];
      if(arg=="--self-test") {selfTest=true;if(i+1<argc)initial=argv[++i];}
      else if(arg=="--self-test-drop") {selfTest=true;selfTestDrop=true;if(i+1<argc)initial=argv[++i];}
      else if(arg=="--smoke-test" && i+1<argc) { selfTest=true; smokeTest=true; initial=argv[++i]; }
      else if(arg=="--frames" && i+1<argc) { smokeFrames=unsigned(std::stoul(argv[++i])); if (!smokeFrames || smokeFrames > 100000) return 2; }
      else if(arg=="--self-test-bindings") { selfTest=true; selfTestBindings=true; }
      else if(arg=="--rom" && i+1<argc) initial=argv[++i];
      else if(arg=="--data-dir" && i+1<argc) dataPath=fs::u8path(argv[++i]);
      else if(arg=="--screenshot" && i+1<argc)screenshotPath=fs::u8path(argv[++i]);
      else if(arg=="--report" && i+1<argc)reportPath=fs::u8path(argv[++i]);
      else if(arg.rfind("-psn_",0)==0)continue;
      else if(arg.size() && arg[0]!='-')initial=arg;
      else {std::cerr << "Unknown argument: " << arg << '\n';return 2;}
    }
    SDL_SetMainReady();
    if(SDL_Init(SDL_INIT_VIDEO|SDL_INIT_AUDIO|SDL_INIT_EVENTS)) {std::cerr<<SDL_GetError()<<'\n';return 1;}
    if(dataPath.empty()) {
      if(selfTest)dataPath=fs::temp_directory_path()/("adv-nes-check-"+std::to_string(getpid()));
      else {char* pref=SDL_GetPrefPath("ADV","NES");if(pref){dataPath=fs::u8path(pref);SDL_free(pref);}}
    }
    std::error_code ec;fs::create_directories(dataPath,ec);
    if(dataPath.empty() || ec){std::cerr<<"Cannot create save directory\n";return 1;}
    std::ifstream bindingsFile(dataPath / "key-bindings.cfg");
    if (bindingsFile && !keyBindings.read(bindingsFile)) std::cerr << "Invalid key bindings; using defaults\n";
    SDL_SetHint(SDL_HINT_RENDER_SCALE_QUALITY,"0");
    window=SDL_CreateWindow("ADV NES",SDL_WINDOWPOS_CENTERED,SDL_WINDOWPOS_CENTERED,768,600,
      SDL_WINDOW_RESIZABLE|SDL_WINDOW_ALLOW_HIGHDPI|(selfTest?SDL_WINDOW_HIDDEN:SDL_WINDOW_SHOWN));
    if(!window){std::cerr<<SDL_GetError()<<'\n';return 1;}
    renderer=SDL_CreateRenderer(window,-1,selfTest?SDL_RENDERER_SOFTWARE:SDL_RENDERER_ACCELERATED);
    if(!renderer)renderer=SDL_CreateRenderer(window,-1,SDL_RENDERER_SOFTWARE);
    if(!renderer){std::cerr<<SDL_GetError()<<'\n';return 1;}
    gameTexture=SDL_CreateTexture(renderer,SDL_PIXELFORMAT_ARGB8888,SDL_TEXTUREACCESS_STREAMING,256,240);
    if(!gameTexture){std::cerr<<SDL_GetError()<<'\n';return 1;}
    if(!selfTest){createMenus();welcomeTexture=makeWelcome();
#ifdef __APPLE__
      [NSApp activateIgnoringOtherApps:YES];
#endif
    }
    if(selfTestBindings) checkBindingsUI();
    if(!initial.empty()) {
      RomInfo info={};std::string message;
      if(inspect(fs::u8path(initial),info,message)) {
        if (selfTestDrop) {
          SDL_Event event = {}; event.type = SDL_DROPFILE;
          event.drop.file = SDL_strdup(initial.c_str()); SDL_PushEvent(&event);
        } else pendingRom=initial;
      }
      else {error(message);if(selfTest)return 2;}
    }
    while(true) {
      ADV_AUTORELEASEPOOL {pump();present();if(!pendingRom.empty()){std::string path=pendingRom;pendingRom.clear();startRom(fs::u8path(path));}SDL_Delay(10);}
    }
  }
}

#ifdef _WIN32
// WinMain receives the original Unicode command line (including Chinese paths).
#include <shellapi.h>
int WINAPI WinMain(HINSTANCE, HINSTANCE, LPSTR, int) {
  int argc = 0;
  LPWSTR* wide = CommandLineToArgvW(GetCommandLineW(), &argc);
  if (!wide) return 1;
  std::vector<std::string> values;
  for (int i = 0; i < argc; ++i) values.push_back(fs::path(wide[i]).u8string());
  LocalFree(wide);
  std::vector<char*> args;
  for (auto& value : values) args.push_back(value.data());
  args.push_back(nullptr);
  return desktopMain(argc, args.data());
}

#else
int main(int argc, char* argv[]) { return desktopMain(argc, argv); }
#endif
