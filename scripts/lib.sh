# Shared helpers for the Loyal 6GB scripts. Sourced, never run directly.
# Rules: no sudo, no system settings, never overwrite or delete an existing path.

die()  { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
warn() { printf 'WARNING: %s\n' "$*" >&2; }
info() { printf '%s\n' "$*"; }

# sha256_of FILE -> prints the lowercase hex digest
sha256_of() {
  local f="$1"
  [[ -f "$f" ]] || die "not a regular file: $f"
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum -- "$f" | awk '{print $1}'
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 -- "$f" | awk '{print $1}'
  elif command -v openssl >/dev/null 2>&1; then
    openssl dgst -sha256 -r -- "$f" | awk '{print $1}'
  else
    die "no SHA-256 tool found (need sha256sum, shasum or openssl)"
  fi
}

# check_sha256 FILE EXPECTED LABEL -> dies on any difference
check_sha256() {
  local f="$1" want="$2" label="$3" got
  [[ "$want" =~ ^[0-9a-f]{64}$ ]] || die "bad expected hash for $label"
  got="$(sha256_of "$f")"
  if [[ "$got" != "$want" ]]; then
    die "SHA-256 mismatch for $label
  file:     $f
  expected: $want
  actual:   $got
Stop. Do not use this file."
  fi
  info "OK  sha256 $label"
}

# file_bytes FILE -> size in bytes
file_bytes() {
  if stat -c %s -- "$1" >/dev/null 2>&1; then stat -c %s -- "$1"; else stat -f %z -- "$1"; fi
}

check_bytes() {
  local f="$1" want="$2" label="$3" got
  got="$(file_bytes "$f")"
  [[ "$got" == "$want" ]] || die "size mismatch for $label: expected $want bytes, got $got"
  info "OK  size   $label ($want bytes)"
}

# require_new_path PATH -> dies if anything exists there, including a dangling symlink
require_new_path() {
  if [[ -e "$1" || -L "$1" ]]; then
    die "refusing to overwrite existing path: $1
This release never overwrites existing files. Choose a new path."
  fi
}

# verify_sums_file DIR -> checks DIR/SHA256SUMS line by line, only for relative paths inside DIR
verify_sums_file() {
  local dir="$1" sums="$1/SHA256SUMS" line want rel n=0
  [[ -f "$sums" ]] || die "missing $sums"
  while IFS= read -r line || [[ -n "$line" ]]; do
    [[ -z "$line" ]] && continue
    want="${line%%  *}"
    rel="${line#*  }"
    [[ "$want" =~ ^[0-9a-f]{64}$ ]] || die "bad line in SHA256SUMS: $line"
    case "$rel" in
      /*|*..*) die "unsafe path in SHA256SUMS: $rel" ;;
    esac
    [[ -f "$dir/$rel" && ! -L "$dir/$rel" ]] || die "listed file missing or a symlink: $rel"
    check_sha256 "$dir/$rel" "$want" "$rel"
    n=$((n + 1))
  done < "$sums"
  [[ $n -gt 0 ]] || die "SHA256SUMS lists no files"
  info "OK  $n files match SHA256SUMS"
}

# free_gib DIR -> whole GiB free on the filesystem holding DIR
free_gib() {
  df -Pk -- "$1" | awk 'NR==2 {print int($4/1024/1024)}'
}

# fetch_verified URL DEST SHA256 LABEL -> downloads to a new file and moves it into place only after the hash matches
fetch_verified() {
  local url="$1" dest="$2" want="$3" label="$4" part
  case "$url" in https://*) ;; *) die "only https sources are allowed: $url" ;; esac
  require_new_path "$dest"
  part="$dest.part"
  require_new_path "$part"
  info "download $label"
  curl --fail --location --proto '=https' --tlsv1.2 --silent --show-error --output "$part" -- "$url" \
    || die "download failed: $url"
  check_sha256 "$part" "$want" "$label"
  mv -n -- "$part" "$dest"
  [[ -f "$dest" && ! -e "$part" ]] || die "could not move $part into place (target appeared meanwhile?)"
}

# find_nvcc_dir -> prints the CUDA toolkit directory (the one that holds bin/nvcc) from the usual places, or fails.
# Order: $CUDA_HOME, $CUDA_PATH, /usr/local/cuda, /opt/cuda, then /usr/local/cuda-<version> (highest version first).
# It only looks; it changes nothing. LOYAL_CUDA_SEARCH_PREFIX (default empty) is put in front of the fixed
# paths /usr/local and /opt so that tests/offline-check.sh can run without a real CUDA installation.
find_nvcc_dir() {
  local pre="${LOYAL_CUDA_SEARCH_PREFIX:-}" d
  for d in "${CUDA_HOME:-}" "${CUDA_PATH:-}" "$pre/usr/local/cuda" "$pre/opt/cuda"; do
    # always an absolute path (a relative $CUDA_HOME would be wrong as soon as the current directory changes)
    if [[ -n "$d" && -x "$d/bin/nvcc" ]]; then (cd "$d" && pwd); return 0; fi
  done
  while IFS= read -r d; do
    if [[ -x "$d/bin/nvcc" ]]; then (cd "$d" && pwd); return 0; fi
  done < <(printf '%s\n' "$pre"/usr/local/cuda-[0-9]* | LC_ALL=C sort -Vr)
  return 1
}

# need_cmd TOOL -> dies if the tool is not on PATH
need_cmd() { command -v "$1" >/dev/null 2>&1 || die "required tool not found: $1"; }
