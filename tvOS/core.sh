#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
sdk=${1:-appletvsimulator}
case "$sdk" in appletvos|appletvsimulator);; *) exit 2;; esac
src=.local/mgba-0.10.5
sh ios/Tools/mgba.sh
out=.local/$sdk
cmake -G "Unix Makefiles" -S "$src" -B "$out" -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
 -DCMAKE_SYSTEM_NAME=tvOS -DCMAKE_OSX_SYSROOT="$(xcrun --sdk "$sdk" --show-sdk-path)" \
 -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=18.0 \
 -DHAVE_POPCOUNT32=OFF -DHAVE_CRC32=OFF -DHAVE_PTHREAD_SET_NAME_NP=OFF -DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY -DLIBMGBA_ONLY=ON \
 -DBUILD_STATIC=ON -DBUILD_SHARED=OFF -DCMAKE_BUILD_TYPE=Release
cmake --build "$out" --target mgba -j4
sed -n 's/^C_DEFINES = //p' "$out"/CMakeFiles/mgba.dir/flags.make > "$out"/defines.rsp
