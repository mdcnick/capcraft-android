#!/usr/bin/env bash
# Offline regression test. Even a successful HTTP response must pass the digest check.
set -euo pipefail
scripts=$(cd "$(dirname "$0")/.." && pwd)
source "$scripts/verified-download.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
unset FFMPEG_VERSION FFMPEG_SHA256
export TMPDIR=$tmp ANDROID_NDK_HOME=$tmp/ndk FFMPEG_WORK_DIR=$tmp/work
mkdir -p "$tmp/bin" "$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/host"
cat > "$tmp/bin/curl" <<'CURL'
#!/usr/bin/env bash
set -eu
while [[ $1 != -o ]]; do shift; done
printf abc > "$2"
CURL
cat > "$tmp/bin/tar" <<'TAR'
#!/usr/bin/env bash
touch "$TMPDIR/extracted"
exit 1
TAR
chmod +x "$tmp/bin/"*
export PATH="$tmp/bin:$PATH"
verified_download https://example.invalid/test "$tmp/good" ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad
for script in ffmpeg-mobile sherpa-mobile; do
  if "$scripts/$script.sh" x86_64-linux-android "$tmp/out" > "$tmp/log" 2>&1; then
    echo "Unexpected success for $script" >&2
    exit 1
  fi
  grep -q 'SHA-256 mismatch' "$tmp/log"
  test ! -e "$tmp/extracted"
done
echo "Both build scripts refused the incorrect digest before extraction."
