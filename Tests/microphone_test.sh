#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
OUT=build/microphone-test
mkdir -p "$OUT"
CXX="xcrun clang++ -std=c++20 -g -O1 -fsanitize=address,undefined -fno-sanitize-recover=undefined -ISources/FrameliftCore/include -ISources/FrameliftCore/RemotePlay/include -Ibuild/chiaki-dist/include -I/opt/homebrew/opt/openssl@3/include"
OBJS=""
for src in Sources/FrameliftCore/LogRedaction.cpp Sources/FrameliftCore/RemotePlay/*.cpp; do
    obj="$OUT/$(basename "$src" .cpp).o"
    $CXX -c "$src" -o "$obj"
    OBJS="$OBJS $obj"
done
L=build/chiaki-dist/lib
$CXX Tests/microphone_test.cpp $OBJS \
    "$L/libchiaki.a" "$L/libcurl.a" "$L/libprotobuf-nanopb.a" "$L/libjerasure.a" \
    "$L/libgf_complete.a" "$L/libopus.a" "$L/libjson-c.a" "$L/libminiupnpc.a" \
    "$L/libevent.a" "$L/libevent_pthreads.a" "$L/libssl.a" "$L/libcrypto.a" \
    -framework CoreServices -framework SystemConfiguration -framework Security -lz -o "$OUT/test"
"$OUT/test"
