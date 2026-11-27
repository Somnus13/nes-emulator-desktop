# Match the upstream Makefile.common (NTSC filter and HD packs disabled).
set(FCE ${CMAKE_CURRENT_SOURCE_DIR}/vendor/fceumm/src)
set(COMMON ${FCE}/drivers/libretro/libretro-common)
file(GLOB FCE_SOURCES CONFIGURE_DEPENDS ${FCE}/*.c ${FCE}/boards/*.c ${FCE}/input/*.c)
set(COMMON_SOURCES
  compat/compat_posix_string.c compat/compat_snprintf.c compat/compat_strcasestr.c
  compat/compat_strl.c compat/fopen_utf8.c encodings/encoding_utf.c
  file/file_path.c file/file_path_io.c streams/file_stream.c streams/file_stream_transforms.c
  string/stdstring.c time/rtime.c vfs/vfs_implementation.c)
foreach(source IN LISTS COMMON_SOURCES)
  list(APPEND FCE_SOURCES ${COMMON}/${source})
endforeach()
list(APPEND FCE_SOURCES ${FCE}/drivers/libretro/libretro.c ${FCE}/drivers/libretro/libretro_dipswitch.c)
add_library(fceumm STATIC ${FCE_SOURCES})
target_include_directories(fceumm PRIVATE ${FCE} ${FCE}/input ${FCE}/boards ${COMMON}/include ${FCE}/drivers/libretro)
target_include_directories(fceumm PUBLIC ${COMMON}/include)
target_compile_definitions(fceumm PRIVATE __LIBRETRO__ PATH_MAX=1024 FCEU_VERSION_NUMERIC=9900 FRONTEND_SUPPORTS_RGB888)
target_compile_options(fceumm PRIVATE -O2)
if(WIN32)
  target_compile_definitions(fceumm PRIVATE _WIN32_WINNT=0x0A00)
  target_link_libraries(fceumm PUBLIC shlwapi)
endif()
