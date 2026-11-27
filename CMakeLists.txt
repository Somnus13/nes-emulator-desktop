cmake_minimum_required(VERSION 3.20)
project(ADV_NES VERSION 0.4.0 LANGUAGES C CXX)
if(APPLE)
  enable_language(OBJCXX)
elseif(NOT WIN32)
  message(FATAL_ERROR "Supported desktop platforms: macOS and Windows")
endif()
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_OBJCXX_STANDARD 17)
set(CMAKE_OSX_DEPLOYMENT_TARGET "15.0")
list(APPEND CMAKE_PREFIX_PATH /opt/homebrew /usr/local)
find_package(SDL2 CONFIG REQUIRED)
find_package(Python3 COMPONENTS Interpreter REQUIRED)
include(cmake/fceumm.cmake)
if(APPLE)
  add_executable(adv-nes MACOSX_BUNDLE src/main.mm)
else()
  add_executable(adv-nes WIN32 src/windows_main.cpp)
  target_compile_definitions(adv-nes PRIVATE NOMINMAX WIN32_LEAN_AND_MEAN _WIN32_WINNT=0x0A00)
  target_link_libraries(adv-nes PRIVATE comdlg32 bcrypt gdi32 shell32)
  target_link_options(adv-nes PRIVATE -static-libgcc -static-libstdc++)
endif()
target_link_libraries(adv-nes PRIVATE fceumm SDL2::SDL2)
if(APPLE)
  target_link_libraries(adv-nes PRIVATE "-framework AppKit" "-framework UniformTypeIdentifiers")
endif()
set_target_properties(adv-nes PROPERTIES
  MACOSX_BUNDLE_BUNDLE_NAME "ADV NES"
  MACOSX_BUNDLE_GUI_IDENTIFIER "dev.adv.nes"
  MACOSX_BUNDLE_INFO_PLIST ${CMAKE_CURRENT_SOURCE_DIR}/Info.plist.in
  OUTPUT_NAME "ADV NES")
if(APPLE)
add_custom_command(TARGET adv-nes POST_BUILD
  COMMAND ${Python3_EXECUTABLE} ${CMAKE_CURRENT_SOURCE_DIR}/tools/package_app.py
    "$<TARGET_BUNDLE_DIR:adv-nes>" "$<TARGET_FILE:SDL2::SDL2>"
    "${CMAKE_CURRENT_SOURCE_DIR}"
  VERBATIM)
else()
  add_custom_command(TARGET adv-nes POST_BUILD
    COMMAND ${Python3_EXECUTABLE} ${CMAKE_CURRENT_SOURCE_DIR}/tools/package_windows.py
      "$<TARGET_FILE:adv-nes>" "$<TARGET_FILE:SDL2::SDL2>"
      "${CMAKE_CURRENT_SOURCE_DIR}" "${CMAKE_C_COMPILER}"
    VERBATIM)
endif()
enable_testing()
add_test(NAME desktop-integration
  COMMAND ${Python3_EXECUTABLE} ${CMAKE_CURRENT_SOURCE_DIR}/tests/integration.py
    "$<TARGET_FILE:adv-nes>" "${CMAKE_CURRENT_SOURCE_DIR}/test-rom/adv-test.nes")

add_executable(key-bindings-test tests/key_bindings_test.cpp)
target_include_directories(key-bindings-test PRIVATE src)
target_link_libraries(key-bindings-test PRIVATE SDL2::SDL2)
if(WIN32)
  target_link_options(key-bindings-test PRIVATE -static-libgcc -static-libstdc++)
endif()
add_test(NAME key-bindings COMMAND key-bindings-test)
