#!/bin/bash
# Offline Linux suite. See HANDOFF.md for Debian dependencies.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p ../obj
W=$(mktemp -d "$PWD/../obj/regression.XXXXXX")
trap 'rm -rf "$W"' EXIT
python3 localization.py
python3 gen.py "$W"
mkdir -p "$W/objc"
printf '#include <Block.h>\n' > "$W/objc/blocks_runtime.h"
flags=(-std=c++14)
if [[ ${TF_SANITIZE:-0} == 1 ]]; then
    flags+=(-fsanitize=address,undefined -fno-omit-frame-pointer -fno-sanitize-recover=all -no-pie)
fi
c++ "${flags[@]}" cache.cpp ../Engine/IndexCache.cpp ../Engine/PieceStore.cpp -lz -pthread -o "$W/cache"
"$W/cache"
c++ "${flags[@]}" resume.cpp ../Engine/Subtitles.cpp -o "$W/resume"
"$W/resume"
cc probe.c -o "$W/probe"
"$W/probe"
cd "$W"
if [[ -n ${TF_GNUSTEP_ROOT:-} ]]; then
    # Optional unpacked Debian packages, with no system-wide installation.
    inc="$TF_GNUSTEP_ROOT/usr/include"
    arch=$(gcc -dumpmachine)
    objc=$(find "$TF_GNUSTEP_ROOT/usr/lib/gcc/$arch" -name objc.h -path '*/include/objc/*' -print -quit)
    lib="$TF_GNUSTEP_ROOT/usr/lib/$arch"
    export LD_LIBRARY_PATH="$lib:${LD_LIBRARY_PATH:-}"
    opts=(-DGNUSTEP -fexceptions -fobjc-exceptions -I"$inc" -I"$inc/$arch/GNUstep" -I"$inc/GNUstep" -I"$(dirname "$(dirname "$objc")")")
    libs=(-L"$lib" -lgnustep-base -l:libobjc.so.4 -lm)
else
    read -ra opts <<< "$(gnustep-config --objc-flags)"
    opts+=(-isystem "$(gcc -print-file-name=include)")
    read -ra libs <<< "$(gnustep-config --base-libs)"
fi
"${CLANG:-clang}" "${opts[@]}" -I. -fobjc-runtime=gcc -fblocks -fconstant-string-class=NSConstantString -w -c ./*.m
gcc -no-pie ./*.o -o run -lBlocksRuntime "${libs[@]}"
./run
