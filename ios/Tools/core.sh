#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
sdk=${1:-iphonesimulator}
case "$sdk" in
  iphoneos|iphonesimulator)
    src=.local/mgba-0.10.5
    sh ios/Tools/mgba.sh
    out=.local/$sdk
    cmake -S "$src" -B "$out" -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
     -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_SYSROOT="$(xcrun --sdk "$sdk" --show-sdk-path)" \
     -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=18.0 \
     -DHAVE_POPCOUNT32=OFF -DHAVE_CRC32=OFF -DHAVE_PTHREAD_SET_NAME_NP=OFF -DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY -DLIBMGBA_ONLY=ON \
     -DBUILD_STATIC=ON -DBUILD_SHARED=OFF -DCMAKE_BUILD_TYPE=Release
    cmake --build "$out" --target mgba -j8
    sed -n 's/^C_DEFINES = //p' "$out"/CMakeFiles/mgba.dir/flags.make > "$out"/defines.rsp
    ;;
  maccatalyst)
    src=.local/mgba-0.10.5
    sh ios/Tools/mgba.sh
    out=.local/macosx
    sysroot="$(xcrun --sdk macosx --show-sdk-path)"
    flags="-target arm64-apple-ios18.0-macabi -isysroot $sysroot -isystem $sysroot/System/iOSSupport/usr/include -iframework $sysroot/System/iOSSupport/System/Library/Frameworks"
    cmake -S "$src" -B "$out" -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
     -DCMAKE_SYSTEM_NAME=Darwin -DCMAKE_OSX_SYSROOT="$sysroot" \
     -DCMAKE_OSX_ARCHITECTURES=arm64 \
     -DCMAKE_C_FLAGS="$flags" -DCMAKE_CXX_FLAGS="$flags" \
     -DHAVE_POPCOUNT32=OFF -DHAVE_CRC32=OFF -DHAVE_PTHREAD_SET_NAME_NP=OFF -DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY -DLIBMGBA_ONLY=ON \
     -DBUILD_STATIC=ON -DBUILD_SHARED=OFF -DCMAKE_BUILD_TYPE=Release
    cmake --build "$out" --target mgba -j8
    sed -n 's/^C_DEFINES = //p' "$out"/CMakeFiles/mgba.dir/flags.make > "$out"/defines.rsp
    ;;
  *) exit 2 ;;
esac
