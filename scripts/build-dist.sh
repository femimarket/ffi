#!/usr/bin/env bash
#
# Builds every supported target and packages one zip per platform under `dist/`
# for direct upload as GitHub release assets.
#
#   dist/
#     RustFFI-apple.zip     — RustFFI.xcframework (iOS device + iOS sim + macOS)
#     RustFFI-android.zip   — {arm64-v8a,armeabi-v7a,x86_64,x86}/librust_ffi.so
#     RustFFI-wasm.zip      — wasm-bindgen output (rust_ffi.js + .wasm + .d.ts)
#
# Requires: rustup toolchain + `wasm-bindgen` CLI + Xcode command-line tools.
# Android NDK paths come from `.cargo/config.toml`.


set -euo pipefail

cd "$(dirname "$0")/.."

DIST=dist
STAGE=$(mktemp -d)
rm -rf "$DIST"
mkdir -p "$DIST"

########################################
# Apple: iOS device, iOS simulator, macOS  →  RustFFI-apple.zip
########################################
echo ">> apple targets"
for t in aarch64-apple-ios aarch64-apple-ios-sim x86_64-apple-ios aarch64-apple-darwin x86_64-apple-darwin; do
    cargo build --release --target "$t"
done

mkdir -p "$STAGE/ios-sim" "$STAGE/macos"
lipo -create \
    target/aarch64-apple-ios-sim/release/librust_ffi.a \
    target/x86_64-apple-ios/release/librust_ffi.a \
    -output "$STAGE/ios-sim/librust_ffi.a"
lipo -create \
    target/aarch64-apple-darwin/release/librust_ffi.a \
    target/x86_64-apple-darwin/release/librust_ffi.a \
    -output "$STAGE/macos/librust_ffi.a"

mkdir -p "$STAGE/apple"
xcodebuild -create-xcframework \
    -library target/aarch64-apple-ios/release/librust_ffi.a -headers include/RustFFI \
    -library "$STAGE/ios-sim/librust_ffi.a"                  -headers include/RustFFI \
    -library "$STAGE/macos/librust_ffi.a"                    -headers include/RustFFI \
    -output "$STAGE/apple/RustFFI.xcframework"
(cd "$STAGE/apple" && zip -qry "$OLDPWD/$DIST/RustFFI-apple.zip" RustFFI.xcframework)

########################################
# Android: 4 ABIs  →  RustFFI-android.zip
########################################
echo ">> android targets"
mkdir -p "$STAGE/android"
for pair in \
    aarch64-linux-android:arm64-v8a \
    armv7-linux-androideabi:armeabi-v7a \
    x86_64-linux-android:x86_64 \
    i686-linux-android:x86
do
    triple="${pair%%:*}"
    abi="${pair##*:}"
    cargo build --release --target "$triple"
    mkdir -p "$STAGE/android/$abi"
    cp "target/$triple/release/librust_ffi.so" "$STAGE/android/$abi/"
done
(cd "$STAGE/android" && zip -qry "$OLDPWD/$DIST/RustFFI-android.zip" .)

########################################
# WebAssembly (wasm-bindgen)  →  RustFFI-wasm.zip
########################################
echo ">> wasm target"
cargo build --release --target wasm32-unknown-unknown
mkdir -p "$STAGE/wasm"
wasm-bindgen "target/wasm32-unknown-unknown/release/rust_ffi.wasm" \
    --out-dir "$STAGE/wasm" \
    --target web
(cd "$STAGE/wasm" && zip -qry "$OLDPWD/$DIST/RustFFI-wasm.zip" .)

rm -rf "$STAGE"

echo
echo ">> dist/ contents:"
ls -lh "$DIST"
