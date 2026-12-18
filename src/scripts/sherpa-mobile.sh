#!/usr/bin/env bash
# Fetches the sherpa-onnx runtime libraries for a phone: the shared
# libraries k2-fsa publishes, which the app carries with it.
#
#   scripts/sherpa-mobile.sh aarch64-linux-android [out-dir]
#   scripts/sherpa-mobile.sh x86_64-linux-android [out-dir]   (the emulator's, never shipped)
#   scripts/sherpa-mobile.sh aarch64-apple-ios     [out-dir]
#
# The version is the one the lockfile resolved for sherpa-onnx-sys, so a
# bump of the crate cannot desynchronise from the libraries.
#
# Android: vendor/sherpa-onnx/jniLibs/<abi>/*.so, the layout an APK's
# native library directory takes, with the NDK's libc++_shared.so beside
# them because onnxruntime loads it. Point SHERPA_ONNX_LIB_DIR at the ABI
# directory to build, and cargo-apk packages the whole tree through
# concat-android's manifest.
#
# iOS: vendor/sherpa-onnx/ios/sherpa-onnx.xcframework, the framework the
# app bundle embeds; SHERPA_ONNX_LIB_DIR is its device slice.
set -euo pipefail

target=${1:?target triple: aarch64-linux-android, x86_64-linux-android or aarch64-apple-ios}
workspace=$(cd "$(dirname "$0")/.." && pwd)
version=$(grep -A1 'name = "sherpa-onnx-sys"' "$workspace/Cargo.lock" | sed -n 's/^version = "\(.*\)"/\1/p')
release=https://github.com/k2-fsa/sherpa-onnx/releases/download
source "$workspace/scripts/verified-download.sh"
case "$version" in
  1.13.7)
    android_sha=7208b26f5109777d1c3c22a45f04665419d6f3ea81f6811a2dfd5ff2d7622e6e
    ios_sha=72db1b34ff75c6b4f3f40a73d46c4241e1c2b23599638975c66ad6dec10bb298
    ;;
  *) echo "Update the verified sherpa-onnx hashes for $version" >&2; exit 1 ;;
esac
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

case "$target" in
  aarch64-linux-android|x86_64-linux-android)
    out=${2:-$workspace/vendor/sherpa-onnx}
    # The ABI's folder, as Android names it.
    abi=arm64-v8a
    [ "$target" = x86_64-linux-android ] && abi=x86_64
    ndk=${ANDROID_NDK_HOME:-${ANDROID_NDK_ROOT:-}}
    if [ -z "$ndk" ]; then
      sdk=${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}}
      ndk=$(ls -d "$sdk"/ndk/* 2>/dev/null | sort -V | tail -1 || true)
    fi
    [ -d "$ndk" ] || { echo "no Android NDK: set ANDROID_NDK_HOME" >&2; exit 1; }
    host_tag=$(ls "$ndk/toolchains/llvm/prebuilt" | head -1)
    echo "Fetching sherpa-onnx $version for Android"
    verified_download "$release/v$version/sherpa-onnx-v$version-android.tar.bz2" "$tmp/android.tar.bz2" "$android_sha"
    tar -xjf "$tmp/android.tar.bz2" -C "$tmp"
    # Keep previously prepared ABIs and only stage the two libraries the engine loads.
    mkdir -p "$out/jniLibs/$abi"
    cp "$tmp/jniLibs/$abi/"{libsherpa-onnx-c-api,libonnxruntime}.so "$out/jniLibs/$abi/"
    cp "$ndk/toolchains/llvm/prebuilt/$host_tag/sysroot/usr/lib/$target/libc++_shared.so" \
      "$out/jniLibs/$abi/"
    echo "sherpa-onnx for Android is in $out/jniLibs"
    echo "  export SHERPA_ONNX_LIB_DIR=$out/jniLibs/$abi"
    ;;
  aarch64-apple-ios)
    out=${2:-$workspace/vendor/sherpa-onnx/ios}
    echo "Fetching sherpa-onnx $version for iOS"
    mkdir -p "$out"
    verified_download "$release/xcframework/sherpa-onnx-v$version-ios-shared-onnxruntime-static.xcframework.zip" "$tmp/ios.zip" "$ios_sha"
    unzip -qo "$tmp/ios.zip" -d "$out"
    framework=$(find "$out" -maxdepth 2 -name '*.xcframework' | head -1)
    [ -n "$framework" ] || { echo "no xcframework in the archive" >&2; exit 1; }
    binary=$framework/ios-arm64/SherpaOnnxC.framework/SherpaOnnxC
    [ -f "$binary" ] || { echo "no device slice in $framework" >&2; exit 1; }
    # The linker looks for the library by its lib-prefixed name; the
    # framework carries the dylib under the framework's own.
    mkdir -p "$out/lib"
    ln -sf "$binary" "$out/lib/libsherpa-onnx-c-api.dylib"
    echo "sherpa-onnx for iOS is $framework"
    echo "  export SHERPA_ONNX_LIB_DIR=$out/lib"
    ;;
  *)
    echo "unknown target $target" >&2; exit 1 ;;
esac
