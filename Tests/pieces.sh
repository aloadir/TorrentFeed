#!/bin/bash
# Optional Linux verification with the same libtorrent sources as build-libs.sh.
set -euo pipefail
cd "$(dirname "$0")"/..
mkdir -p obj/tests
c++ -std=c++14 -DNDEBUG -DTORRENT_ABI_VERSION=2 -DTORRENT_NO_DEPRECATE \
    -ffunction-sections -Wl,--gc-sections -IEngine -isystem lib/libtorrent-include -isystem lib/boost-include \
    Tests/pieces.cpp Engine/{IndexCache,PieceStore}.cpp \
    third_party/libtorrent-rasterbar-1.2.20/src/{hasher,sha1,sha1_hash}.cpp \
    -lz -pthread -o obj/tests/pieces
obj/tests/pieces
