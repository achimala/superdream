cmake_minimum_required(VERSION 3.21)
project(superdream_desktop C CXX)

# Run desktop/setup.py instead of configuring by hand. It fetches the pinned
# dependencies into .local/, builds the emulator core and passes these paths.
set(DEPS "" CACHE PATH "Folder holding imgui, json, brotli and stb")
set(MGBA_SOURCE "" CACHE PATH "mGBA 0.10.5 source tree")
set(MGBA_BUILD "" CACHE PATH "Folder holding libmgba.a and its generated headers")
set(MGBA_DEFINES "" CACHE STRING "Definitions the core was compiled with")
set(APP_NAME "superdream" CACHE STRING "Window title and data folder name")
option(INDEPENDENT "Build with the neutral name, as TRADEMARKS.md asks of forks" OFF)
if(INDEPENDENT AND APP_NAME STREQUAL "superdream")
  set(APP_NAME "Console")
endif()
foreach(required DEPS MGBA_SOURCE MGBA_BUILD)
  if(NOT EXISTS "${${required}}")
    message(FATAL_ERROR "${required} is not set. Run: python desktop/setup.py")
  endif()
endforeach()

set(CMAKE_C_STANDARD 11)
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
if(NOT CMAKE_BUILD_TYPE)
  set(CMAKE_BUILD_TYPE Release)
endif()

find_package(SDL3 REQUIRED CONFIG)
find_package(OpenGL REQUIRED)

set(IMGUI "${DEPS}/imgui")
add_library(vendor STATIC
  ${IMGUI}/imgui.cpp ${IMGUI}/imgui_draw.cpp ${IMGUI}/imgui_tables.cpp ${IMGUI}/imgui_widgets.cpp
  ${IMGUI}/backends/imgui_impl_sdl3.cpp ${IMGUI}/backends/imgui_impl_opengl3.cpp)
target_include_directories(vendor SYSTEM PUBLIC
  ${IMGUI} ${IMGUI}/backends ${DEPS}/json ${DEPS}/stb)
# Only the decoder, for compact graphics packs.
file(GLOB brotli_sources ${DEPS}/brotli/c/common/*.c ${DEPS}/brotli/c/dec/*.c)
add_library(brotli STATIC ${brotli_sources})
target_include_directories(brotli SYSTEM PUBLIC ${DEPS}/brotli/c/include)
target_link_libraries(vendor PUBLIC SDL3::SDL3)

# The only code that talks to mGBA, shared with the iOS console.
add_library(core STATIC src/Core.c)
separate_arguments(core_defines NATIVE_COMMAND "${MGBA_DEFINES}")
target_compile_options(core PRIVATE ${core_defines})
target_include_directories(core PRIVATE ${MGBA_SOURCE}/include ${MGBA_BUILD}/include)
target_link_libraries(core PUBLIC "${MGBA_BUILD}/libmgba.a")
if(WIN32)
  target_link_libraries(core PUBLIC ws2_32 shlwapi)
else()
  target_link_libraries(core PUBLIC m)
endif()

# Everything that works without a window, shared with the headless checks.
add_library(engine STATIC
  src/Library.cpp src/Content.cpp src/Hash.cpp src/Files.cpp src/Audio.cpp)
target_link_libraries(engine PUBLIC core vendor brotli)

add_executable(console
  src/Main.cpp src/Settings.cpp src/Input.cpp src/Gl.cpp src/Meadow.cpp src/Player.cpp
  src/Grove.cpp src/Shell.cpp)
set_target_properties(console PROPERTIES OUTPUT_NAME "${APP_NAME}")
target_compile_definitions(console PRIVATE APP_NAME="${APP_NAME}")
target_link_libraries(console PRIVATE engine OpenGL::GL)

add_executable(checks tests/Check.cpp)
target_link_libraries(checks PRIVATE engine)

if(CMAKE_CXX_COMPILER_ID MATCHES "Clang|GNU")
  foreach(target engine console checks)
    target_compile_options(${target} PRIVATE -Wall -Wextra -Wno-missing-field-initializers)
  endforeach()
endif()
if(WIN32)
  # No console window, and no runtime DLLs to ship apart from SDL3.
  set_target_properties(console PROPERTIES WIN32_EXECUTABLE ON)
  if(MINGW)
    target_link_options(console PRIVATE -static)
    target_link_options(checks PRIVATE -static)
  endif()
  add_custom_command(TARGET console POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
      $<TARGET_FILE:SDL3::SDL3> $<TARGET_FILE_DIR:console>)
endif()
