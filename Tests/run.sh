#!/bin/bash
# Runs the app's own logic on Linux. Needs:  sudo apt install clang gobjc libgnustep-base-dev libblocksruntime-dev python3
set -euo pipefail
cd "$(dirname "$0")"; W=$PWD/../obj/tests; mkdir -p "$W"
python3 localization.py
python3 gen.py "$W"
c++ -std=c++14 cache.cpp ../Engine/IndexCache.cpp ../Engine/PieceStore.cpp -lz -pthread -o "$W/cache"
"$W/cache"
c++ -std=c++14 resume.cpp ../Engine/Subtitles.cpp -o "$W/resume"
"$W/resume"
cc probe.c -o "$W/probe"
"$W/probe"
INC=$(ls -d /usr/lib/gcc/*/*/include/objc | tail -1)
FLAGS=$(gnustep-config --objc-flags | tr ' ' '\n' | grep -vE '^-fblocks|^-M|^-g|^-O' | tr '\n' ' ')
cd "$W"
clang $FLAGS -isystem "$(dirname "$INC")" -fobjc-runtime=gcc -fblocks -fconstant-string-class=NSConstantString -w \
  test.m TFBackup.m AFCore.m AFHistory.m TFProvider.m TFNyaaFeed.m TFSourcePreferences.m TFJSON.m -o run -lBlocksRuntime $(gnustep-config --base-libs)
./run
