// Included only by the Windows build. UI uses system fonts and native menus.
static void createMenus() {
  SDL_SysWMinfo wm = {}; SDL_VERSION(&wm.version);
  if (!SDL_GetWindowWMInfo(window, &wm)) return;
  HMENU bar = CreateMenu(), file = CreatePopupMenu(), game = CreatePopupMenu(), view = CreatePopupMenu(), settings = CreatePopupMenu();
  AppendMenuW(file, MF_STRING, Open, L"打开游戏…\tCtrl+O");
  AppendMenuW(file, MF_STRING, TestRom, L"内置测试游戏\tCtrl+T");
  AppendMenuW(file, MF_STRING, Close, L"关闭游戏\tCtrl+W");
  AppendMenuW(file, MF_SEPARATOR, 0, nullptr);
  AppendMenuW(file, MF_STRING, Quit, L"退出\tCtrl+Q");
  AppendMenuW(game, MF_STRING, Pause, L"暂停 / 继续\tCtrl+P");
  AppendMenuW(game, MF_STRING, Reset, L"重新开始\tCtrl+R");
  AppendMenuW(game, MF_STRING, Mute, L"静音 / 恢复声音\tCtrl+M");
  for (int i = 1; i <= 4; ++i) {
    std::wstring title = std::to_wstring(i) + L" 倍像素大小\tCtrl+" + std::to_wstring(i);
    AppendMenuW(view, MF_STRING, Scale1 + i - 1, title.c_str());
  }
  AppendMenuW(view, MF_STRING, Fullscreen, L"全屏\tF11");
  AppendMenuW(bar, MF_POPUP, UINT_PTR(file), L"文件");
  AppendMenuW(bar, MF_POPUP, UINT_PTR(game), L"游戏");
  AppendMenuW(settings, MF_STRING, Bindings, L"键位绑定…\tCtrl+,");
  AppendMenuW(bar, MF_POPUP, UINT_PTR(settings), L"设置");
  AppendMenuW(bar, MF_POPUP, UINT_PTR(view), L"窗口");
  SetMenu(wm.info.win.window, bar); DrawMenuBar(wm.info.win.window);
  SDL_EventState(SDL_SYSWMEVENT, SDL_ENABLE);
}
static SDL_Texture* makeWelcome(bool bindings) {
  const int width = 1536, height = 1200;
  BITMAPINFO info = {}; info.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
  info.bmiHeader.biWidth = width; info.bmiHeader.biHeight = -height;
  info.bmiHeader.biPlanes = 1; info.bmiHeader.biBitCount = 32; info.bmiHeader.biCompression = BI_RGB;
  HDC dc = CreateCompatibleDC(nullptr); void* data = nullptr;
  HBITMAP bitmap = CreateDIBSection(dc, &info, DIB_RGB_COLORS, &data, nullptr, 0);
  if (!dc || !bitmap) { if (dc) DeleteDC(dc); return nullptr; }
  HGDIOBJ old = SelectObject(dc, bitmap); SetBkMode(dc, TRANSPARENT);
  auto box = [&](int x, int y, int w, int h, COLORREF color) {
    RECT area{x*2,y*2,(x+w)*2,(y+h)*2}; HBRUSH brush = CreateSolidBrush(color);
    FillRect(dc, &area, brush); DeleteObject(brush);
  };
  auto text = [&](int x, int y, const wchar_t* value, int size, COLORREF color, int weight = FW_NORMAL) {
    HFONT font = CreateFontW(-size*2,0,0,0,weight,FALSE,FALSE,FALSE,DEFAULT_CHARSET,
        OUT_DEFAULT_PRECIS,CLIP_DEFAULT_PRECIS,CLEARTYPE_QUALITY,DEFAULT_PITCH,L"Microsoft YaHei UI");
    HGDIOBJ previous = SelectObject(dc, font); SetTextColor(dc, color);
    TextOutW(dc, x*2, y*2, value, int(wcslen(value)));
    SelectObject(dc, previous); DeleteObject(font);
  };
  const COLORREF green = RGB(33,92,71), ink = RGB(31,31,31), muted = RGB(110,110,110);
  if (bindings) {
    box(0,0,768,600,RGB(245,245,240));
    text(64,30,L"设置 / 控制器",15,green,FW_SEMIBOLD);
    text(64,72,L"键位绑定",34,ink,FW_SEMIBOLD);
    text(64,130,fs::u8path(bindingNotice).c_str(),17,muted);
    for (int i = 0; i < 8; ++i) {
      int x = i < 4 ? 64 : 400, y = 180 + (i % 4) * 68;
      bool active = i == bindingCapture;
      box(x,y,304,56,active ? green : RGB(255,255,255));
      COLORREF color = active ? RGB(255,255,255) : ink;
      text(x+16,y+15,fs::u8path(bindingNames[i]).c_str(),17,color,FW_SEMIBOLD);
      std::string key = active ? "按键…" : SDL_GetScancodeName(keyBindings.keys[i]);
      text(x+174,y+16,fs::u8path(key).c_str(),15,color);
      if (i == bindingSelected && bindingCapture < 0) box(x,y+53,304,3,green);
    }
    text(64,466,L"重复按键会交换绑定；Esc 取消录入或返回。更改自动保存。",15,muted);
    box(64,520,200,48,RGB(255,255,255)); text(90,531,L"恢复默认",18,ink,FW_SEMIBOLD);
    box(528,520,176,48,green); text(594,531,L"完成",18,RGB(255,255,255),FW_SEMIBOLD);
  } else {
  box(0,0,768,600,RGB(245,245,240));
  text(64,42,L"ADV  /  NES",15,green,FW_SEMIBOLD);
  text(64,118,L"把熟悉的游戏，",42,ink,FW_SEMIBOLD);
  text(64,174,L"带回屏幕。",42,ink,FW_SEMIBOLD);
  text(64,254,L"打开本地 .nes 文件，或把游戏直接拖进窗口。",19,muted);
  box(64,320,640,64,green);
  text(92,336,L"打开游戏",21,RGB(255,255,255),FW_SEMIBOLD);
  text(600,339,L"Ctrl+O",18,RGB(255,255,255));
  text(64,414,L"首次使用？按 Ctrl+T 打开内置测试游戏。",16,muted);
  box(64,475,640,1,RGB(212,212,212));
  text(64,501,L"默认：方向键移动    Z / X 动作    Enter 开始    右 Shift 选择",15,ink);
  text(64,534,L"设置 → 键位绑定，可自定义游戏按键。",15,muted);
  }
  GdiFlush();
  SDL_Texture* texture = SDL_CreateTexture(renderer, SDL_PIXELFORMAT_ARGB8888, SDL_TEXTUREACCESS_STATIC, width, height);
  if (texture) { SDL_SetTextureBlendMode(texture, SDL_BLENDMODE_NONE); SDL_UpdateTexture(texture, nullptr, data, width*4); }
  SelectObject(dc, old); DeleteObject(bitmap); DeleteDC(dc);
  return texture;
}
