#!/usr/bin/env bash
# Test the actual Gradle staging task in an isolated copy. The engine is a tiny
# NDK fixture. The sherpa, ONNX and libc++ binaries are the real build inputs.
set -euo pipefail
workspace=$(cd "$(dirname "$0")/../.." && pwd)
libs=$workspace/vendor/sherpa-onnx/jniLibs
for abi in x86_64 arm64-v8a; do
  [[ -d $libs/$abi ]] || { echo "Prepare sherpa-mobile.sh for $abi first" >&2; exit 1; }
done
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
android=$workspace/crates/capcraft-android/android
mkdir -p "$tmp/android/app"
cp -R "$android"/{gradle,gradle.properties,gradlew,settings.gradle.kts,build.gradle.kts} "$tmp/android/"
cp "$android/app/build.gradle.kts" "$tmp/android/app/"
cd "$tmp/android"
export CARGO=$tmp/fixture-cargo
cat > "$CARGO" <<'STUB'
#!/usr/bin/env bash
set -eu
[[ $1 == ndk ]]
while [[ $# -gt 0 ]]; do
  case "$1" in
    -t) abi=$2; shift 2 ;;
    -o) out=$2; shift 2 ;;
    *) shift ;;
  esac
done
case "$abi" in
  x86_64) target=x86_64-linux-android ;;
  arm64-v8a) target=aarch64-linux-android ;;
  *) exit 2 ;;
esac
mkdir -p "$out/$abi"
compiler=("$ANDROID_NDK_HOME"/toolchains/llvm/prebuilt/*/bin/"${target}29-clang")
echo 'int fixture(void) { return 1; }' | "${compiler[0]}" -shared -x c - -o "$out/$abi/libcapcraft_android.so"
touch "$out/$abi/leftover.so"
STUB
chmod +x "$CARGO"
stage() {
  ./gradlew --max-workers=2 -Dorg.gradle.jvmargs=-Xmx1400m --no-configuration-cache :app:cargoBuildDebug "-Pcapcraft.abis=$1"
}
out=app/build/generated/jniLibs/cargoBuildDebug
for abi in x86_64 arm64-v8a; do
  export SHERPA_ONNX_LIB_DIR=$libs/$abi
  stage "$abi"
  test "$(find "$out" -name '*.so' | wc -l)" -eq 4
  test -s "$out/$abi/libcapcraft_android.so"
  for lib in libsherpa-onnx-c-api.so libonnxruntime.so libc++_shared.so; do
    cmp "$libs/$abi/$lib" "$out/$abi/$lib"
  done
done
# Deliberately leave the ARM runtime selected for an x86-64 build.
if stage x86_64 > "$tmp/reject.log" 2>&1; then
  echo "Incorrect architecture accepted" >&2
  exit 1
fi
grep -q 'Expected an Android x86_64 library' "$tmp/reject.log" || { cat "$tmp/reject.log"; exit 1; }
echo "Both ABIs staged correctly and a mismatched runtime was rejected."
