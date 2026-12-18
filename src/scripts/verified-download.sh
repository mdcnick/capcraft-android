# Shared by the mobile build scripts. Only extract a checked archive.
verified_download() {
  local url=$1 file=$2 expected=$3 actual
  [[ "$expected" =~ ^[[:xdigit:]]{64}$ ]] || { echo "Missing SHA-256 for $url" >&2; return 1; }
  curl --proto '=https' --proto-redir '=https' -fsSL --retry 5 --retry-all-errors -o "$file" "$url" || return 1
  if command -v sha256sum >/dev/null; then
    actual=$(sha256sum < "$file") || return 1
  else
    actual=$(shasum -a 256 < "$file") || return 1
  fi
  if [[ ${actual%% *} != "$expected" ]]; then
    echo "SHA-256 mismatch for $url" >&2
    return 1
  fi
}
