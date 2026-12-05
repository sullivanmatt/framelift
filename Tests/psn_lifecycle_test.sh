#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
mkdir -p build/psn-lifecycle
xcrun clang -O1 -g -fsanitize=address,undefined -Wno-deprecated-declarations \
    -Ibuild/chiaki-dist/include -I/opt/homebrew/opt/json-c/include \
    -I/opt/homebrew/opt/miniupnpc/include -I/opt/homebrew/opt/libevent/include \
    -Ithird_party/chiaki-ng/third-party/curl/include -I/opt/homebrew/opt/openssl@3/include \
    Tests/psn_lifecycle_test.c \
    build/chiaki-dist/lib/libchiaki.a build/chiaki-dist/lib/libcurl.a \
    build/chiaki-dist/lib/libprotobuf-nanopb.a build/chiaki-dist/lib/libjerasure.a \
    build/chiaki-dist/lib/libgf_complete.a build/chiaki-dist/lib/libopus.a \
    build/chiaki-dist/lib/libjson-c.a build/chiaki-dist/lib/libminiupnpc.a \
    build/chiaki-dist/lib/libevent.a build/chiaki-dist/lib/libevent_pthreads.a \
    build/chiaki-dist/lib/libssl.a build/chiaki-dist/lib/libcrypto.a \
    -framework CoreServices -framework SystemConfiguration -framework Security -lz \
    -o build/psn-lifecycle/test
build/psn-lifecycle/test
