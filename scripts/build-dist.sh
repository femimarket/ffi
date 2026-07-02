#!/usr/bin/env bash
#
# Builds every supported target and lays them out under `dist/` so consumers
# can pull binaries directly from GitHub.
#
#   dist/
#     apple/RustFFI.xcframework/         iOS device + iOS sim + macOS
#     android/{arm64-v8a,armeabi-v7a,x86_64,x86}/librust_ffi.so
#     wasm/{rust_ffi.js,rust_ffi_bg.wasm,rust_ffi.d.ts,...}
#
# Requires: rustup toolchain + `wasm-bindgen` CLI + Xcode command-line tools.
# Android NDK paths come from `.cargo/config.toml`.

set -euo pipefail

cd "$(dirname "$0")/.."

DIST=dist
rm -rf "$DIST"
mkdir -p "$DIST"

########################################
# Apple: iOS device, iOS simulator, macOS
########################################
echo ">> apple targets"
for t in aarch64-apple-ios aarch64-apple-ios-sim x86_64-apple-ios aarch64-apple-darwin x86_64-apple-darwin; do
    cargo build --release --target "$t"
done

TMP=$(mktemp -d)
lipo -create \
    target/aarch64-apple-ios-sim/release/librust_ffi.a \
    target/x86_64-apple-ios/release/librust_ffi.a \
    -output "$TMP/ios-sim.a"
lipo -create \
    target/aarch64-apple-darwin/release/librust_ffi.a \
    target/x86_64-apple-darwin/release/librust_ffi.a \
    -output "$TMP/macos.a"

mkdir -p "$DIST/apple"
xcodebuild -create-xcframework \
    -library target/aarch64-apple-ios/release/librust_ffi.a -headers include/RustFFI \
    -library "$TMP/ios-sim.a"                                -headers include/RustFFI \
    -library "$TMP/macos.a"                                  -headers include/RustFFI \
    -output "$DIST/apple/RustFFI.xcframework"
rm -rf "$TMP"

########################################
# Android: 4 ABIs
########################################
echo ">> android targets"
mkdir -p "$DIST/android"
for pair in \
    aarch64-linux-android:arm64-v8a \
    armv7-linux-androideabi:armeabi-v7a \
    x86_64-linux-android:x86_64 \
    i686-linux-android:x86
do
    triple="${pair%%:*}"
    abi="${pair##*:}"
    cargo build --release --target "$triple"
    mkdir -p "$DIST/android/$abi"
    cp "target/$triple/release/librust_ffi.so" "$DIST/android/$abi/"
done

########################################
# WebAssembly (wasm-bindgen)
########################################
echo ">> wasm target"
cargo build --release --target wasm32-unknown-unknown
mkdir -p "$DIST/wasm"
wasm-bindgen "target/wasm32-unknown-unknown/release/rust_ffi.wasm" \
    --out-dir "$DIST/wasm" \
    --target web

echo
echo ">> dist/ contents:"
find "$DIST" -maxdepth 4 -type f | sort
