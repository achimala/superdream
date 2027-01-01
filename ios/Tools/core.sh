#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
sdk=${1:-iphonesimulator}
case "$sdk" in
  iphoneos|iphonesimulator)
    platform=(-DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_DEPLOYMENT_TARGET=18.0) ;;
  maccatalyst)
    target=arm64-apple-ios18.0-macabi
    platform=(-DCMAKE_C_COMPILER_TARGET="$target" -DCMAKE_CXX_COMPILER_TARGET="$target") ;;
  *) exit 2 ;;
esac
src=.local/mgba-0.10.5
sh ios/Tools/mgba.sh
out=.local/$sdk
if [[ "$sdk" == maccatalyst ]]; then
  sdk=macosx
  # mGBA also calls xcrun without an explicit SDK during configuration.
  SDKROOT=$(xcrun --sdk "$sdk" --show-sdk-path)
  export SDKROOT
fi
cmake -S "$src" -B "$out" -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
 "${platform[@]}" -DCMAKE_OSX_SYSROOT="$(xcrun --sdk "$sdk" --show-sdk-path)" \
 -DCMAKE_OSX_ARCHITECTURES=arm64 \
 -DHAVE_POPCOUNT32=OFF -DHAVE_CRC32=OFF -DHAVE_PTHREAD_SET_NAME_NP=OFF -DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY -DLIBMGBA_ONLY=ON \
 -DBUILD_STATIC=ON -DBUILD_SHARED=OFF -DCMAKE_BUILD_TYPE=Release
cmake --build "$out" --target mgba -j8
sed -n 's/^C_DEFINES = //p' "$out"/CMakeFiles/mgba.dir/flags.make > "$out"/defines.rsp
