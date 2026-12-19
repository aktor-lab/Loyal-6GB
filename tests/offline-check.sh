#!/usr/bin/env bash
# Offline check of the scripts with placeholder files. No GPU, no build, no download, no model weights.
#
# It copies this repository into a temporary directory, swaps the pinned model hashes and the llama.cpp commit for
# placeholders that match tiny fake files, and then checks:
#   - shell and Python syntax,
#   - that SHA256SUMS lists every file and verifies, and that README.md and AGENTS.md state the same pins as scripts/pins.sh,
#   - the hash verification path (matching, mismatching, unsafe list entries),
#   - the refuse-to-overwrite guards,
#   - start.sh, verify.sh (static and --smoke against a stand-in server) and the early stops of install.sh,
#   - optionally, with --base-tree and --loyal-patch, that each patch applies to a copy of a matching llama.cpp tree.
#
# Usage: tests/offline-check.sh [--tmp NEW_DIR] [--base-tree DIR (--loyal-patch FILE | --tree-has-loyal)]
#   --tmp          a directory that does not exist yet (default: a new directory from mktemp -d)
#   --base-tree    a local llama.cpp tree at the pinned commit (read only, copied first)
#   --loyal-patch  LoyalAI's runtime patch for that tree (read only)
#   --tree-has-loyal  the base tree already carries LoyalAI's patch (use instead of --loyal-patch)
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SELF_DIR/.." && pwd)"
# shellcheck source=../scripts/pins.sh
. "$ROOT_DIR/scripts/pins.sh"
# shellcheck source=../scripts/lib.sh
. "$ROOT_DIR/scripts/lib.sh"
# die() in lib.sh exits; the tests below call lib functions only inside subshells.

T=""
BASE_TREE=""
LOYAL_PATCH=""
TREE_HAS_LOYAL=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --tmp)         T="${2:-}"; shift 2 ;;
    --base-tree)   BASE_TREE="${2:-}"; shift 2 ;;
    --loyal-patch) LOYAL_PATCH="${2:-}"; shift 2 ;;
    --tree-has-loyal) TREE_HAS_LOYAL=1; shift ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done
if [[ -z "$T" ]]; then T="$(mktemp -d "${TMPDIR:-/tmp}/loyal-offline-check.XXXXXXXX")"; else mkdir -- "$T" || { echo "--tmp must be a new directory" >&2; exit 2; }; fi
# Normalise the path the same way the scripts do (cd + pwd). A TMPDIR with a trailing slash (the macOS default) would
# otherwise give "…/T//loyal-offline-check.X", and the paths the scripts print (single slash) would not match the tests' own.
T="$(cd "$T" && pwd)"
case "$T" in "$ROOT_DIR"/*) echo "--tmp must be outside the repository" >&2; exit 2 ;; esac

PASS=0; FAIL=0; SKIP=0
ok()   { PASS=$((PASS + 1)); printf 'PASS  %s\n' "$1"; }
bad()  { FAIL=$((FAIL + 1)); printf 'FAIL  %s\n' "$1"; [[ -n "${2:-}" ]] && printf '%s\n' "$2" | sed 's/^/      /' | head -n 12; }
skip() { SKIP=$((SKIP + 1)); printf 'SKIP  %s\n' "$1"; }

# expect_ok DESC CMD... / expect_fail DESC PATTERN CMD...
expect_ok() {
  local desc="$1"; shift
  local out; out="$("$@" 2>&1)"; local rc=$?
  if [[ $rc -eq 0 ]]; then ok "$desc"; else bad "$desc (exit $rc)" "$out"; fi
}
expect_fail() {
  local desc="$1" pat="$2"; shift 2
  local out; out="$("$@" 2>&1)"; local rc=$?
  if [[ $rc -eq 0 ]]; then bad "$desc (expected a failure, got exit 0)" "$out"
  elif [[ -n "$pat" ]] && ! grep -qiF -- "$pat" <<<"$out"; then bad "$desc (failed, but without the expected message '$pat')" "$out"
  else ok "$desc"; fi
}

echo "temp dir: $T"
echo

# ---------------------------------------------------------------- 1. syntax
echo "== 1. Syntax"
for f in scripts/pins.sh scripts/lib.sh scripts/install.sh scripts/start.sh scripts/verify.sh scripts/make-sums.sh tests/offline-check.sh; do
  expect_ok "bash -n $f" bash -n "$ROOT_DIR/$f"
done
for f in repack_q2.py tests/stub_llama_server.py; do
  expect_ok "python syntax $f" python3 -I -c 'import ast,sys; ast.parse(open(sys.argv[1], encoding="utf-8").read())' "$ROOT_DIR/$f"
done
if command -v shellcheck >/dev/null 2>&1; then
  expect_ok "shellcheck scripts" shellcheck -x -S warning "$ROOT_DIR"/scripts/*.sh
else
  skip "shellcheck not installed"
fi

# ---------------------------------------------------------------- 2. repository consistency
echo
echo "== 2. Repository files and pins"
expect_ok "SHA256SUMS verifies" bash -c ". '$ROOT_DIR/scripts/lib.sh'; verify_sums_file '$ROOT_DIR'"
mine="$("$ROOT_DIR/scripts/make-sums.sh" 2>&1)"
if [[ "$mine" == "$(cat "$ROOT_DIR/SHA256SUMS")" ]]; then ok "SHA256SUMS lists exactly the files in the repository"; else bad "SHA256SUMS differs from make-sums.sh output" "$(diff <(printf '%s\n' "$mine") "$ROOT_DIR/SHA256SUMS" | head -n 8)"; fi
if [[ "$(sha256_of "$ROOT_DIR/patches/tq1.patch")" == "$TQ1_PATCH_SHA256" && "$(sha256_of "$ROOT_DIR/patches/q2.patch")" == "$Q2_PATCH_SHA256" && "$(sha256_of "$ROOT_DIR/repack_q2.py")" == "$REPACK_SHA256" ]]; then
  ok "patches and converter match the pinned hashes"; else bad "patches or converter do not match scripts/pins.sh"; fi

extract_added() { # PATCH PATH -> prints the new file's content
  python3 -I - "$1" "$2" <<'EOF'
import sys
patch, path = sys.argv[1], sys.argv[2]
out, on, inhunk = [], False, False
for l in open(patch, encoding="utf-8").read().split("\n"):
    if l.startswith("diff --git"):
        on, inhunk = l.endswith("b/" + path), False
        continue
    if on:
        if l.startswith("@@"):
            inhunk = True
        elif inhunk and l.startswith("+"):
            out.append(l[1:])
sys.stdout.write("\n".join(out) + "\n")
EOF
}
extract_added "$ROOT_DIR/patches/tq1.patch" "$TQ1K_PATH" > "$T/tq1k.cuh"
extract_added "$ROOT_DIR/patches/q2.patch" "$Q2CFG_PATH" > "$T/q2cfg.h"
[[ "$(sha256_of "$T/tq1k.cuh")" == "$TQ1K_SHA256" ]] && ok "file added by tq1.patch has the pinned hash" || bad "tq1k.cuh hash differs from pins.sh"
[[ "$(sha256_of "$T/q2cfg.h")" == "$Q2CFG_SHA256" ]] && ok "file added by q2.patch has the pinned hash" || bad "q2cfg.h hash differs from pins.sh"

for v in LLAMACPP_COMMIT LOYAL_MODEL_REV LOYAL_PATCH_SHA256 MODEL_SHA256 Q2_SHA256 TQ1_PATCH_SHA256 Q2_PATCH_SHA256 REPACK_SHA256 TQ1K_SHA256 Q2CFG_SHA256; do
  val="${!v}"
  if grep -qF -- "$val" "$ROOT_DIR/AGENTS.md"; then ok "AGENTS.md states $v"; else bad "AGENTS.md does not state $v ($val)"; fi
done
for v in LLAMACPP_COMMIT LOYAL_MODEL_REV LOYAL_PATCH_SHA256 MODEL_SHA256 Q2_SHA256 TQ1_PATCH_SHA256 Q2_PATCH_SHA256 TQ1K_SHA256 Q2CFG_SHA256; do
  val="${!v}"
  if grep -qF -- "$val" "$ROOT_DIR/README.md"; then ok "README.md states $v"; else bad "README.md does not state $v ($val)"; fi
done
grep -qF "GGML_TQ1K_RPW1=1" "$ROOT_DIR/README.md" && grep -qF "GGML_TQ1K_RPWN=4" "$ROOT_DIR/README.md" && [[ "$TQ1K_RPW1" == 1 && "$TQ1K_RPWN" == 4 ]] \
  && ok "README.md and pins.sh agree on RPW1=1 RPWN=4" || bad "RPW1/RPWN differ between README.md and pins.sh"
grep -qF "Install with Your Coding Agent (Copy-Paste Prompt)" "$ROOT_DIR/README.md" && ok "README.md has the copy-paste prompt section" || bad "README.md lacks the copy-paste prompt section"
# the prompt must run verify.sh --smoke before it starts the server (--smoke starts a second server on the same GPU)
smoke_line="$(grep -nF "./scripts/verify.sh --smoke" "$ROOT_DIR/README.md" | head -n 1 | cut -d: -f1)"
start_line="$(grep -nF "start the server with ./scripts/start.sh" "$ROOT_DIR/README.md" | head -n 1 | cut -d: -f1)"
if [[ -n "$smoke_line" && -n "$start_line" && "$smoke_line" -lt "$start_line" ]]; then ok "README.md prompt runs verify.sh --smoke before start.sh"; else bad "README.md prompt order: verify.sh --smoke must come before start.sh" "smoke line '$smoke_line', start line '$start_line'"; fi

# ---------------------------------------------------------------- 3. hash path and guards (lib.sh)
echo
echo "== 3. Hash verification and refuse-to-overwrite (lib.sh)"
H="$T/hashcase"; mkdir -- "$H"
printf 'placeholder\n' > "$H/a.txt"
hv="$(sha256_of "$H/a.txt")"
LIB=". '$ROOT_DIR/scripts/lib.sh'"
expect_ok   "check_sha256 accepts the right hash"        bash -c "$LIB; check_sha256 '$H/a.txt' '$hv' placeholder"
expect_fail "check_sha256 stops on a wrong hash" "mismatch" bash -c "$LIB; check_sha256 '$H/a.txt' '$(printf '0%.0s' $(seq 1 64))' placeholder"
expect_fail "check_sha256 stops on a malformed expected hash" "bad expected" bash -c "$LIB; check_sha256 '$H/a.txt' 'xyz' placeholder"
expect_fail "check_bytes stops on a wrong size" "size mismatch" bash -c "$LIB; check_bytes '$H/a.txt' 999 placeholder"
printf '%s  a.txt\n' "$hv" > "$H/SHA256SUMS"
expect_ok   "verify_sums_file accepts a correct list" bash -c "$LIB; verify_sums_file '$H'"
printf 'tampered\n' > "$H/b.txt"; printf '%s  b.txt\n' "$hv" >> "$H/SHA256SUMS"
expect_fail "verify_sums_file stops when a listed file was changed" "mismatch" bash -c "$LIB; verify_sums_file '$H'"
printf '%s  /etc/hosts\n' "$hv" > "$H/SHA256SUMS"
expect_fail "verify_sums_file refuses absolute paths" "unsafe" bash -c "$LIB; verify_sums_file '$H'"
printf '%s  ../a.txt\n' "$hv" > "$H/SHA256SUMS"
expect_fail "verify_sums_file refuses '..' paths" "unsafe" bash -c "$LIB; verify_sums_file '$H'"
ln -s a.txt "$H/link.txt"; printf '%s  link.txt\n' "$hv" > "$H/SHA256SUMS"
expect_fail "verify_sums_file refuses symlinks" "symlink" bash -c "$LIB; verify_sums_file '$H'"

expect_ok   "require_new_path accepts a new path" bash -c "$LIB; require_new_path '$H/does-not-exist'"
expect_fail "require_new_path refuses an existing file" "refusing to overwrite" bash -c "$LIB; require_new_path '$H/a.txt'"
expect_fail "require_new_path refuses an existing directory" "refusing to overwrite" bash -c "$LIB; require_new_path '$H'"
ln -s "$H/nowhere" "$H/dangling"
expect_fail "require_new_path refuses a dangling symlink" "refusing to overwrite" bash -c "$LIB; require_new_path '$H/dangling'"
expect_fail "fetch_verified refuses plain http" "https" bash -c "$LIB; fetch_verified http://example.invalid/x '$H/new' '$hv' x"
expect_fail "fetch_verified refuses an existing target before any download" "refusing to overwrite" bash -c "$LIB; fetch_verified https://example.invalid/x '$H/a.txt' '$hv' x"
expect_fail "fetch_verified refuses an existing .part file" "refusing to overwrite" bash -c "$LIB; : > '$H/p.part'; fetch_verified https://example.invalid/x '$H/p' '$hv' x"

# ---------------------------------------------------------------- 4. sandbox with placeholder pins
echo
echo "== 4. Scripts against placeholders"
printf 'fake model file\n' > "$T/fake-model.gguf"
printf 'fake repacked file\n' > "$T/fake-q2.gguf"
FM="$(sha256_of "$T/fake-model.gguf")"; FQ="$(sha256_of "$T/fake-q2.gguf")"

# a tiny git repo stands in for the llama.cpp checkout
BASE="$T/fake-llamacpp"; mkdir -p "$BASE/ggml/src/ggml-cuda"
git -C "$T" init -q "$BASE"
printf '// base mmvq.cu\n' > "$BASE/ggml/src/ggml-cuda/mmvq.cu"
printf '// base convert.cu\n' > "$BASE/ggml/src/ggml-cuda/convert.cu"
git -C "$BASE" add -A
GIT_AUTHOR_DATE="2000-01-01T00:00:00" GIT_COMMITTER_DATE="2000-01-01T00:00:00" \
  git -C "$BASE" -c user.name=placeholder -c user.email=placeholder@example.invalid commit -q -m placeholder
FC="$(git -C "$BASE" rev-parse HEAD)"

new_sandbox() { # NAME -> sets SB to the sandbox repo path
  SB="$T/$1/repo"; mkdir -p "$SB"
  cp -R "$ROOT_DIR/scripts" "$ROOT_DIR/patches" "$ROOT_DIR/licenses" "$ROOT_DIR/tests" "$SB/"
  cp "$ROOT_DIR"/{README.md,AGENTS.md,LICENSE,NOTICES.md,repack_q2.py,.gitignore} "$SB/"
  python3 -I - "$SB/scripts/pins.sh" "$FC" "$FM" "$FQ" "$(file_bytes "$T/fake-model.gguf")" "$(file_bytes "$T/fake-q2.gguf")" <<'PYEND'
import re, sys
p, commit, fm, fq, bm, bq = sys.argv[1:7]
s = open(p).read()
s = re.sub(r'^LLAMACPP_COMMIT=.*$', 'LLAMACPP_COMMIT="%s"' % commit, s, flags=re.M)
s = re.sub(r'^MODEL_SHA256=.*$', 'MODEL_SHA256="%s"' % fm, s, flags=re.M)
s = re.sub(r'^MODEL_BYTES=.*$', 'MODEL_BYTES=%s' % bm, s, flags=re.M)
s = re.sub(r'^Q2_SHA256=.*$', 'Q2_SHA256="%s"' % fq, s, flags=re.M)
s = re.sub(r'^Q2_BYTES=.*$', 'Q2_BYTES=%s' % bq, s, flags=re.M)
open(p, 'w').write(s)
PYEND
  find "$SB" -type f -name '*.sh' -exec chmod +x {} +
  "$SB/scripts/make-sums.sh" > "$SB/../sums.tmp" && mv "$SB/../sums.tmp" "$SB/SHA256SUMS"
}

make_work() { # SANDBOX_NAME VARIANT -> sets WD to a fake finished work directory
  local v="$2"
  WD="$T/$1/work-$v"; mkdir -p "$WD/build/bin"
  cp -R "$BASE" "$WD/src"
  if [[ "$v" == tq1 ]]; then
    cp "$T/tq1k.cuh" "$WD/src/$TQ1K_PATH"
    printf '#include "tq1k.cuh"\nstatic int e = 0; // GGML_TQ1K_RPW1\n' >> "$WD/src/ggml/src/ggml-cuda/convert.cu"
    NEWP="$TQ1_PATCH_SHA256"
  else
    cp "$T/q2cfg.h" "$WD/src/$Q2CFG_PATH"
    printf '#include "q2cfg.h"\n' >> "$WD/src/ggml/src/ggml-cuda/mmvq.cu"
    NEWP="$Q2_PATCH_SHA256"
  fi
  cp "$ROOT_DIR/tests/stub_llama_server.py" "$WD/build/bin/llama-server"; chmod +x "$WD/build/bin/llama-server"
  {
    echo "variant=$v"; echo "llamacpp_commit=$FC"; echo "loyal_patch_sha256=$LOYAL_PATCH_SHA256"
    echo "variant_patch_sha256=$NEWP"; echo "cuda_arch=120"; echo "built=yes"; echo "model_path="
  } > "$WD/BUILD-INFO.txt"
}

# 4a. install.sh --dry-run: hash path and overwrite guard
new_sandbox s1
expect_ok   "install.sh --dry-run (tq1) passes and prints the plan" bash -c "'$SB/scripts/install.sh' --dry-run --variant tq1 --work-dir '$T/s1/newwork' | grep -q 'Dry run'"
[[ ! -e "$T/s1/newwork" ]] && ok "--dry-run created nothing" || bad "--dry-run created the work directory"
expect_ok   "install.sh --dry-run (q2) passes" "$SB/scripts/install.sh" --dry-run --variant q2 --work-dir "$T/s1/newwork2"
mkdir -- "$T/s1/existing"
expect_fail "install.sh refuses an existing work directory" "refusing to overwrite" "$SB/scripts/install.sh" --dry-run --variant tq1 --work-dir "$T/s1/existing"
expect_fail "install.sh refuses an unknown variant" "variant" "$SB/scripts/install.sh" --dry-run --variant xx
expect_fail "install.sh refuses --model-file together with --download-model" "either" "$SB/scripts/install.sh" --dry-run --variant tq1 --model-file "$T/fake-model.gguf" --download-model
expect_fail "install.sh refuses --create-venv for tq1" "q2" "$SB/scripts/install.sh" --dry-run --variant tq1 --create-venv
# non-dry run on this machine must stop at the machine check and create nothing
expect_fail "install.sh stops at the machine check (not Linux with a supported GPU) and creates nothing" "" "$SB/scripts/install.sh" --variant tq1 --work-dir "$T/s1/shouldnotexist"
[[ ! -e "$T/s1/shouldnotexist" ]] && ok "no work directory was created by the stopped run" || bad "a stopped run created a work directory"

# 4a2. default work directory (no --work-dir). Stand-ins for uname, nvcc, nvidia-smi, c++, cmake and curl let install.sh pass
# its machine checks without a GPU; the clone comes from the local placeholder repository; the stand-in curl records the call
# and fails, so nothing is downloaded and the run stops right after the step that makes the work directory.
make_default_sandbox() { # NAME -> SB with local clone URL, no disk requirement, and ST with the stand-ins
  new_sandbox "$1"
  python3 -I - "$SB/scripts/pins.sh" "file://$BASE" <<'PYPINS'
import re, sys
p, url = sys.argv[1:3]
s = open(p).read()
s = re.sub(r'^LLAMACPP_URL=.*$', 'LLAMACPP_URL="%s"' % url, s, flags=re.M)
s = re.sub(r'^NEED_GIB_TQ1=.*$', 'NEED_GIB_TQ1=0', s, flags=re.M)
s = re.sub(r'^NEED_GIB_Q2=.*$', 'NEED_GIB_Q2=0', s, flags=re.M)
open(p, 'w').write(s)
PYPINS
  "$SB/scripts/make-sums.sh" > "$SB/../sums.tmp" && mv "$SB/../sums.tmp" "$SB/SHA256SUMS"
  ST="$T/$1/stubs"; mkdir -p "$ST"
  printf '#!/bin/sh\nif [ "${1:-}" = "-s" ]; then echo Linux; else exec /usr/bin/uname "$@"; fi\n' > "$ST/uname"
  printf '#!/bin/sh\necho "Cuda compilation tools, release 13.3 (stand-in)"\n' > "$ST/nvcc"
  printf '#!/bin/sh\necho "NVIDIA GeForce RTX 5060 Ti, 12.0"\n' > "$ST/nvidia-smi"
  printf '#!/bin/sh\nexit 0\n' > "$ST/c++"
  printf '#!/bin/sh\nexit 0\n' > "$ST/cmake"
  printf '#!/bin/sh\necho "$@" >> "%s/curl-calls.txt"\nexit 22\n' "$ST" > "$ST/curl"
  chmod +x "$ST"/*
}
make_default_sandbox s1b; DS="$SB"; DST="$ST"
[[ ! -e "$DS/work" ]] && ok "default path: the repository has no work/ before the run" || bad "default path: work/ exists before the run"
out="$(env PATH="$DST:$PATH" "$DS/scripts/install.sh" --variant tq1 2>&1)"; rc=$?
if [[ $rc -ne 0 && "$out" == *"Step 3"* && "$out" == *"created $DS/work"* && "$out" != *"parent directory"* && "$out" == *"download failed"* ]]; then
  ok "install.sh without --work-dir makes ./work and gets as far as the first download (stopped there by the stand-in curl)"
else bad "install.sh default work directory" "exit $rc"$'\n'"$out"; fi
nwd="$(find "$DS/work" -mindepth 1 -maxdepth 1 -type d -name 'tq1-*' | wc -l | tr -d ' ')"
[[ "$nwd" == 1 && -d "$(find "$DS/work" -mindepth 2 -maxdepth 2 -type d -name src | head -n 1)/.git" ]] && ok "default path: one new work directory in ./work with the pinned checkout" || bad "default path: expected one tq1-* directory with src/.git" "found $nwd"
[[ "$(wc -l < "$DST/curl-calls.txt" | tr -d ' ')" == 1 && "$(cat "$DST/curl-calls.txt")" == *"https://"* ]] && ok "default path: the only network call was the one the stand-in curl caught" || bad "default path: unexpected curl calls" "$(cat "$DST/curl-calls.txt" 2>&1)"
first_wd="$(find "$DS/work" -mindepth 1 -maxdepth 1 -type d -name 'tq1-*' | head -n 1)"
sleep 1
out="$(env PATH="$DST:$PATH" "$DS/scripts/install.sh" --variant tq1 2>&1)"; rc=$?
nwd="$(find "$DS/work" -mindepth 1 -maxdepth 1 -type d -name 'tq1-*' | wc -l | tr -d ' ')"
if [[ $rc -ne 0 && "$nwd" == 2 && -d "$first_wd/src" && "$out" != *"created $DS/work"* ]]; then ok "default path: a second run reuses ./work, makes a new directory and leaves the first one alone"; else bad "default path: second run" "exit $rc, directories $nwd"$'\n'"$out"; fi
git -C "$DS" init -q . 2>/dev/null
[[ -z "$(git -C "$DS" status --porcelain --untracked-files=all -- work 2>/dev/null)" ]] && ok "default path: ./work is ignored by git (.gitignore)" || bad "default path: ./work is not ignored by git"
# an explicit --work-dir keeps the strict rule: the parent must exist, and nothing is made
out="$(env PATH="$DST:$PATH" "$DS/scripts/install.sh" --variant tq1 --work-dir "$T/s1b/missing/parent/w" 2>&1)"; rc=$?
if [[ $rc -ne 0 && "$out" == *"parent directory"* && ! -e "$T/s1b/missing" ]]; then ok "explicit --work-dir with a missing parent still stops and creates nothing"; else bad "explicit --work-dir with a missing parent" "exit $rc"$'\n'"$out"; fi
# a path named work that is not a directory is never replaced
make_default_sandbox s1c; : > "$SB/work"
out="$(env PATH="$ST:$PATH" "$SB/scripts/install.sh" --variant tq1 2>&1)"; rc=$?
if [[ $rc -ne 0 && "$out" == *"not a directory"* && -f "$SB/work" && ! -s "$SB/work" ]]; then ok "default path: an existing file named work is not touched"; else bad "default path with a file named work" "exit $rc"$'\n'"$out"; fi

# 4a3. nvcc not on PATH: the installer looks in the usual CUDA folders, accepts --cuda-home, or stops with a message that names the fix.
# PATH is cut down to the stand-ins plus the system directories; the search folders are moved under a temporary prefix.
make_default_sandbox s1d; ES="$SB"; EST="$ST"
mv "$EST/nvcc" "$EST/nvcc.disabled"
NOCUDA_PATH="$EST:/usr/bin:/bin"
FAKE_ROOT="$T/s1d/root"; mkdir -p "$FAKE_ROOT/usr/local" "$FAKE_ROOT/opt"
mk_fake_cuda() { # DIR VERSION-TEXT -> a toolkit directory with a stand-in nvcc
  mkdir -p "$1/bin"
  printf '#!/bin/sh\necho "Build %s (stand-in)"\n' "$2" > "$1/bin/nvcc"; chmod +x "$1/bin/nvcc"
}
if PATH="$NOCUDA_PATH" command -v nvcc >/dev/null 2>&1; then
  skip "nvcc-not-on-PATH checks: the system directories already hold a real nvcc"
else
  out="$(env PATH="$NOCUDA_PATH" LOYAL_CUDA_SEARCH_PREFIX="$FAKE_ROOT" "$ES/scripts/install.sh" --variant tq1 --work-dir "$T/s1d/w-none" 2>&1)"; rc=$?
  if [[ $rc -ne 0 && "$out" == *"required tool not found: nvcc"* && "$out" == *"--cuda-home"* && "$out" == *"export PATH="* && ! -e "$T/s1d/w-none" ]]; then
    ok "no nvcc anywhere: install.sh stops, names the fix (PATH or --cuda-home) and creates nothing"
  else bad "install.sh with no nvcc anywhere" "exit $rc"$'\n'"$out"; fi

  mk_fake_cuda "$FAKE_ROOT/usr/local/cuda-12.9" "cuda_12.9"
  mk_fake_cuda "$FAKE_ROOT/usr/local/cuda-13.3" "cuda_13.3"
  mk_fake_cuda "$FAKE_ROOT/usr/local/cuda-13.10" "cuda_13.10"
  out="$(env PATH="$NOCUDA_PATH" LOYAL_CUDA_SEARCH_PREFIX="$FAKE_ROOT" "$ES/scripts/install.sh" --variant tq1 --work-dir "$T/s1d/w-auto" 2>&1)"; rc=$?
  if [[ "$out" == *"nvcc from $FAKE_ROOT/usr/local/cuda-13.10/bin"* && "$out" == *"cuda_13.10"* && "$out" == *"Step 3"* ]]; then
    ok "nvcc found in /usr/local/cuda-<version>: the highest version wins (13.10 over 13.3 and 12.9), the run goes on to step 3"
  else bad "install.sh auto-detects nvcc in the usual folders" "exit $rc"$'\n'"$out"; fi

  mk_fake_cuda "$FAKE_ROOT/usr/local/cuda" "cuda_default_link"
  out="$(env PATH="$NOCUDA_PATH" LOYAL_CUDA_SEARCH_PREFIX="$FAKE_ROOT" "$ES/scripts/install.sh" --variant tq1 --work-dir "$T/s1d/w-link" 2>&1)"
  [[ "$out" == *"nvcc from $FAKE_ROOT/usr/local/cuda/bin"* ]] && ok "/usr/local/cuda is preferred over versioned folders" || bad "install.sh prefers /usr/local/cuda" "$out"

  mk_fake_cuda "$T/s1d/own-cuda" "cuda_own"
  out="$(env PATH="$NOCUDA_PATH" LOYAL_CUDA_SEARCH_PREFIX="$FAKE_ROOT" "$ES/scripts/install.sh" --variant tq1 --cuda-home "$T/s1d/own-cuda" --work-dir "$T/s1d/w-opt" 2>&1)"; rc=$?
  if [[ "$out" == *"nvcc from $T/s1d/own-cuda/bin"* && "$out" == *"cuda_own"* && "$out" == *"Step 3"* ]]; then
    ok "--cuda-home DIR is used before the usual folders"
  else bad "install.sh --cuda-home" "exit $rc"$'\n'"$out"; fi
  # The installer must pass --cuda-home's runtime lib directory to child tools,
  # even when CUDA exposes only the target lib directory (and also has stubs).
  TEST_CUDA="$T/s1d/target-only-cuda"
  mkdir -p "$TEST_CUDA/bin" "$TEST_CUDA/targets/x86_64-linux/lib" "$TEST_CUDA/targets/x86_64-linux/lib/stubs"
  printf '#!/bin/sh\nprintf "%%s\\n" "${LD_LIBRARY_PATH-<unset>}" > "%s/seen-ld"\necho "Build fake nvcc"\n' "$T/s1d" > "$TEST_CUDA/bin/nvcc"
  chmod +x "$TEST_CUDA/bin/nvcc"
  out="$(env -u LD_LIBRARY_PATH PATH="$NOCUDA_PATH" "$ES/scripts/install.sh" --variant tq1 --cuda-home "$TEST_CUDA" --work-dir "$T/s1d/w-target-only" 2>&1)"; rc=$?
  seen="$(cat "$T/s1d/seen-ld" 2>/dev/null || true)"
  if [[ "$seen" == "$TEST_CUDA/targets/x86_64-linux/lib" && "$seen" != *stubs* && "$seen" != *: ]]; then
    ok "install.sh passes target toolkit lib to nvcc child without inherited LD_LIBRARY_PATH or stubs"
  else bad "install.sh target-only CUDA library path" "seen '$seen'"$'\n'"$out"; fi
  out="$(env LD_LIBRARY_PATH=/foreign/lib PATH="$NOCUDA_PATH" "$ES/scripts/install.sh" --variant tq1 --cuda-home "$TEST_CUDA" --work-dir "$T/s1d/w-target-only-foreign" 2>&1)"; rc=$?
  seen="$(cat "$T/s1d/seen-ld" 2>/dev/null || true)"
  if [[ "$seen" == "$TEST_CUDA/targets/x86_64-linux/lib:/foreign/lib" && "$seen" != *stubs* && "$seen" != *: ]]; then
    ok "install.sh prepends target toolkit lib and preserves foreign LD_LIBRARY_PATH"
  else bad "install.sh target-only CUDA path with existing entry" "seen '$seen'"$'\n'"$out"; fi
  [[ -e "$T/s1d/w-opt/BUILD-INFO.txt" ]] && bad "BUILD-INFO.txt exists although the run was stopped before the build" || ok "the stand-in run stopped before the build, as intended"

  # a relative --cuda-home is made absolute (BUILD-INFO.txt is read later from any directory), a missing one stops with a clear message
  out="$(cd "$T/s1d" && env PATH="$NOCUDA_PATH" LOYAL_CUDA_SEARCH_PREFIX="$FAKE_ROOT" "$ES/scripts/install.sh" --variant tq1 --cuda-home own-cuda --work-dir "$T/s1d/w-rel" 2>&1)"; rc=$?
  if [[ "$out" == *"nvcc from $T/s1d/own-cuda/bin"* && "$out" == *"cuda_own"* && "$out" == *"Step 3"* ]]; then
    ok "a relative --cuda-home is resolved to an absolute path"
  else bad "install.sh --cuda-home with a relative path" "exit $rc"$'\n'"$out"; fi
  out="$(cd "$T/s1d" && env PATH="$NOCUDA_PATH" "$ES/scripts/install.sh" --variant tq1 --cuda-home no-such-dir --work-dir "$T/s1d/w-rel2" 2>&1)"; rc=$?
  if [[ $rc -ne 0 && "$out" == *"--cuda-home no-such-dir is not a directory"* && ! -e "$T/s1d/w-rel2" ]]; then
    ok "a --cuda-home that is not a directory stops with a clear message and creates nothing"
  else bad "install.sh --cuda-home with a missing directory" "exit $rc"$'\n'"$out"; fi

  mkdir -p "$T/s1d/emptydir/bin"
  out="$(env PATH="$NOCUDA_PATH" "$ES/scripts/install.sh" --variant tq1 --cuda-home "$T/s1d/emptydir" --work-dir "$T/s1d/w-bad" 2>&1)"; rc=$?
  if [[ $rc -ne 0 && "$out" == *"has no executable bin/nvcc"* && ! -e "$T/s1d/w-bad" ]]; then
    ok "--cuda-home without bin/nvcc stops and creates nothing"
  else bad "install.sh --cuda-home on a directory without nvcc" "exit $rc"$'\n'"$out"; fi
fi
LIBT=". '$ROOT_DIR/scripts/lib.sh'"
mk_fake_cuda "$T/s1d/env-cuda" "cuda_env"
out="$(env CUDA_HOME="$T/s1d/env-cuda" LOYAL_CUDA_SEARCH_PREFIX="$FAKE_ROOT" bash -c "$LIBT; find_nvcc_dir")"
[[ "$out" == "$T/s1d/env-cuda" ]] && ok "find_nvcc_dir prefers \$CUDA_HOME over the fixed folders" || bad "find_nvcc_dir with CUDA_HOME" "$out"
out="$(cd "$T/s1d" && env CUDA_HOME="env-cuda" LOYAL_CUDA_SEARCH_PREFIX="$FAKE_ROOT" bash -c "$LIBT; find_nvcc_dir")"
[[ "$out" == "$T/s1d/env-cuda" ]] && ok "find_nvcc_dir turns a relative \$CUDA_HOME into an absolute path" || bad "find_nvcc_dir with a relative CUDA_HOME" "$out"
expect_fail "find_nvcc_dir fails when nothing is there" "" env -u CUDA_HOME -u CUDA_PATH LOYAL_CUDA_SEARCH_PREFIX="$T/s1d/empty-prefix" bash -c "$LIBT; find_nvcc_dir"

new_sandbox s2
printf '\n# tampered\n' >> "$SB/patches/tq1.patch"
expect_fail "install.sh stops when a patch was changed (SHA256SUMS)" "mismatch" "$SB/scripts/install.sh" --dry-run --variant tq1 --work-dir "$T/s2/w"
new_sandbox s3
# regenerate SHA256SUMS after the change, so only the pinned hash in pins.sh can catch it
printf '\n# tampered\n' >> "$SB/patches/q2.patch"
"$SB/scripts/make-sums.sh" > "$SB/../sums.tmp" && mv "$SB/../sums.tmp" "$SB/SHA256SUMS"
expect_fail "install.sh stops when a patch differs from the pinned hash even if SHA256SUMS was regenerated" "pinned" "$SB/scripts/install.sh" --dry-run --variant q2 --work-dir "$T/s3/w"

# 4b. start.sh
new_sandbox s4; make_work s4 tq1; TWD="$WD"; make_work s4 q2; QWD="$WD"
out="$("$SB/scripts/start.sh" --variant tq1 --work-dir "$TWD" --model "$T/fake-model.gguf" --dry-run 2>&1)"; rc=$?
if [[ $rc -eq 0 && "$out" == *"GGML_TQ1K=1 GGML_TQ1K_RPW1=1 GGML_TQ1K_RPWN=4"* && "$out" == *"-ngl 99 -fa on -ctk f16 -ctv f16 -c 81920 -np 1 -b 2048 -ub 1024 -t 8"* && "$out" == *"--host 127.0.0.1"* ]]; then ok "start.sh tq1 sets RPW1=1 RPWN=4, the default flags (-c 81920, -ub 1024) and binds 127.0.0.1"; else bad "start.sh tq1 dry run" "$out"; fi
out="$("$SB/scripts/start.sh" --variant tq1 --work-dir "$TWD" --model "$T/fake-model.gguf" --kernel off --dry-run 2>&1)"
[[ "$out" == *"GGML_TQ1K=0 GGML_TQ1K_RPW1=1"* ]] && ok "start.sh --kernel off sets GGML_TQ1K=0" || bad "start.sh --kernel off" "$out"
out="$("$SB/scripts/start.sh" --variant q2 --work-dir "$QWD" --model "$T/fake-q2.gguf" --dry-run 2>&1)"; rc=$?
if [[ $rc -eq 0 && "$out" == *"env: none needed"* && "$out" != *GGML_TQ1K_RPW1* ]]; then ok "start.sh q2 sets no tq1 variables"; else bad "start.sh q2 dry run" "$out"; fi
expect_fail "start.sh stops on a model with the wrong hash" "mismatch" "$SB/scripts/start.sh" --variant tq1 --work-dir "$TWD" --model "$T/fake-q2.gguf" --dry-run
expect_fail "start.sh refuses --kernel off for q2" "only for tq1" "$SB/scripts/start.sh" --variant q2 --work-dir "$QWD" --model "$T/fake-q2.gguf" --kernel off --dry-run
expect_fail "start.sh needs a server binary" "work-dir" "$SB/scripts/start.sh" --variant tq1 --model "$T/fake-model.gguf" --dry-run
# CUDA libraries: when BUILD-INFO.txt records a CUDA folder from outside PATH (cuda_home=), start.sh puts its lib64 in front of
# LD_LIBRARY_PATH for the server process only. The "server" here is a small script that prints what it sees.
mkdir -p "$T/s4/fakecuda/lib64"
printf '#!/bin/sh\necho "SEEN_LD=${LD_LIBRARY_PATH:-}"\n' > "$T/s4/printld"; chmod +x "$T/s4/printld"
cp -R "$QWD" "$T/s4/work-cuda"; echo "cuda_home=$T/s4/fakecuda" >> "$T/s4/work-cuda/BUILD-INFO.txt"
out="$(env -u LD_LIBRARY_PATH "$SB/scripts/start.sh" --variant q2 --work-dir "$T/s4/work-cuda" --server-bin "$T/s4/printld" --model "$T/fake-q2.gguf" 2>&1)"; rc=$?
if [[ $rc -eq 0 && "$out" == *"SEEN_LD=$T/s4/fakecuda/lib64"* ]]; then ok "start.sh puts the recorded CUDA lib64 into LD_LIBRARY_PATH of the server process"; else bad "start.sh LD_LIBRARY_PATH from BUILD-INFO" "$out"; fi
out="$(env LD_LIBRARY_PATH=/my/own/libs "$SB/scripts/start.sh" --variant q2 --work-dir "$T/s4/work-cuda" --server-bin "$T/s4/printld" --model "$T/fake-q2.gguf" 2>&1)"
[[ "$out" == *"SEEN_LD=$T/s4/fakecuda/lib64:/my/own/libs"* ]] && ok "start.sh keeps the user's own LD_LIBRARY_PATH behind the CUDA folder" || bad "start.sh keeps the user's LD_LIBRARY_PATH" "$out"
out="$(env -u LD_LIBRARY_PATH "$SB/scripts/start.sh" --variant q2 --work-dir "$QWD" --server-bin "$T/s4/printld" --model "$T/fake-q2.gguf" 2>&1)"
[[ "$out" == *"SEEN_LD="* && "$out" != *"fakecuda"* && "$out" != *"LD_LIBRARY_PATH includes"* ]] && ok "start.sh leaves LD_LIBRARY_PATH alone when no CUDA folder was recorded" || bad "start.sh without a recorded CUDA folder" "$out"

# 4c. verify.sh, static
expect_ok   "verify.sh static check passes on a correct tq1 work dir" "$SB/scripts/verify.sh" --variant tq1 --work-dir "$TWD" --model "$T/fake-model.gguf"
expect_ok   "verify.sh static check passes on a correct q2 work dir"  "$SB/scripts/verify.sh" --variant q2 --work-dir "$QWD" --model "$T/fake-q2.gguf"
expect_fail "verify.sh stops when the wrong variant is checked" "variant" "$SB/scripts/verify.sh" --variant q2 --work-dir "$TWD"
expect_fail "verify.sh stops on a wrong model file" "mismatch" "$SB/scripts/verify.sh" --variant tq1 --work-dir "$TWD" --model "$T/fake-q2.gguf"
cp -R "$TWD" "$T/s4/work-mixed"; cp "$T/q2cfg.h" "$T/s4/work-mixed/src/$Q2CFG_PATH"
expect_fail "verify.sh stops when both patches are in one tree" "other variant" "$SB/scripts/verify.sh" --variant tq1 --work-dir "$T/s4/work-mixed"
cp -R "$TWD" "$T/s4/work-badfile"; printf '// changed\n' >> "$T/s4/work-badfile/src/$TQ1K_PATH"
expect_fail "verify.sh stops when the added file differs from the pinned hash" "mismatch" "$SB/scripts/verify.sh" --variant tq1 --work-dir "$T/s4/work-badfile"
cp -R "$TWD" "$T/s4/work-nomarker"; printf '// base convert.cu\n' > "$T/s4/work-nomarker/src/ggml/src/ggml-cuda/convert.cu"
expect_fail "verify.sh stops when the source lacks the patch lines" "convert.cu" "$SB/scripts/verify.sh" --variant tq1 --work-dir "$T/s4/work-nomarker"

# 4d. verify.sh --smoke against the stand-in server
PORT="$(python3 -I -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()')"
out="$("$SB/scripts/verify.sh" --variant tq1 --work-dir "$TWD" --model "$T/fake-model.gguf" --smoke --port "$PORT" --wait 30 2>&1)"; rc=$?
if [[ $rc -eq 0 && "$out" == *"same text with the kernel on and off"* ]]; then ok "verify.sh --smoke (tq1) passes with the stand-in server and compares kernel on/off"; else bad "verify.sh --smoke tq1" "$out"; fi
out="$(STUB_DIFF=1 "$SB/scripts/verify.sh" --variant tq1 --work-dir "$TWD" --model "$T/fake-model.gguf" --smoke --port "$PORT" --wait 30 2>&1)"; rc=$?
if [[ $rc -ne 0 && "$out" == *"differs between our kernel"* ]]; then ok "verify.sh --smoke stops when the text differs with the kernel off"; else bad "verify.sh --smoke difference case" "$out"; fi
out="$("$SB/scripts/verify.sh" --variant q2 --work-dir "$QWD" --model "$T/fake-q2.gguf" --smoke --port "$PORT" --wait 30 2>&1)"; rc=$?
if [[ $rc -eq 0 && "$out" != *"GGML_TQ1K=0"* && "$out" == *"ALL REQUIRED CHECKS PASSED"* ]]; then ok "verify.sh --smoke (q2) passes with the stand-in server and prints a clean pass"; else bad "verify.sh --smoke q2" "$out"; fi
out="$(STUB_ANSWER=142 "$SB/scripts/verify.sh" --variant q2 --work-dir "$QWD" --model "$T/fake-q2.gguf" --smoke --port "$PORT" --wait 30 2>&1)"; rc=$?
if [[ $rc -eq 0 && "$out" == *"expected an answer containing 144"* && "$out" == *"1 WARNING(S) WERE PRINTED"* && "$out" == *"Not a clean pass"* && "$out" != *"ALL REQUIRED CHECKS PASSED"* ]]; then ok "verify.sh --smoke keeps a missing 144 a warning, and the last line is not a clean pass"; else bad "verify.sh --smoke warning case" "exit $rc"$'\n'"$out"; fi
if python3 -I -c 'import socket,sys; s=socket.socket(); s.settimeout(1); sys.exit(0 if s.connect_ex(("127.0.0.1",'"$PORT"'))==0 else 1)'; then bad "a stand-in server is still running after verify.sh"; else ok "verify.sh stopped its own server"; fi
# a port that is in use must stop the smoke test before anything starts
python3 -I -c 'import socket,time; s=socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(("127.0.0.1",'"$PORT"')); s.listen(1); time.sleep(8)' &
BUSY=$!; sleep 1
expect_fail "verify.sh --smoke refuses a port that is in use" "already in use" "$SB/scripts/verify.sh" --variant tq1 --work-dir "$TWD" --model "$T/fake-model.gguf" --smoke --port "$PORT" --wait 5
kill "$BUSY" 2>/dev/null; wait "$BUSY" 2>/dev/null

# ---------------------------------------------------------------- 5. patches against a matching tree (optional)
echo
echo "== 5. git apply --check against a matching llama.cpp tree"
if [[ -n "$BASE_TREE" && ( -n "$LOYAL_PATCH" || "$TREE_HAS_LOYAL" -eq 1 ) ]]; then
  if [[ -n "$LOYAL_PATCH" ]]; then
    expect_ok "LoyalAI patch has the pinned hash" bash -c ". '$ROOT_DIR/scripts/lib.sh'; check_sha256 '$LOYAL_PATCH' '$LOYAL_PATCH_SHA256' loyal"
  fi
  for v in tq1 q2; do
    P="$T/apply-$v"; mkdir -p "$P"
    cp -R "$BASE_TREE/." "$P/"
    if [[ -n "$LOYAL_PATCH" ]]; then
      expect_ok "LoyalAI patch applies to a copy of the tree ($v copy)" git -C "$P" apply --check "$LOYAL_PATCH"
      git -C "$P" apply "$LOYAL_PATCH" 2>/dev/null
    fi
    expect_ok "patches/$v.patch applies (git apply --check) to a copy of the tree" git -C "$P" apply --check "$ROOT_DIR/patches/$v.patch"
    expect_ok "patches/$v.patch applies (git apply) to a copy of the tree" git -C "$P" apply "$ROOT_DIR/patches/$v.patch"
  done
  [[ "$(sha256_of "$T/apply-tq1/$TQ1K_PATH")" == "$TQ1K_SHA256" ]] && ok "tree after tq1.patch: added file has the pinned hash" || bad "tree after tq1.patch: added file differs"
  [[ "$(sha256_of "$T/apply-q2/$Q2CFG_PATH")" == "$Q2CFG_SHA256" ]] && ok "tree after q2.patch: added file has the pinned hash" || bad "tree after q2.patch: added file differs"
else
  skip "no --base-tree with --loyal-patch (or --tree-has-loyal) given"
fi

echo
echo "RESULT: $PASS passed, $FAIL failed, $SKIP skipped"
echo "Not covered: GPU, CUDA build, real llama.cpp clone, real downloads, the 6 GB model, the converter run, the real kernel behaviour."
[[ $FAIL -eq 0 ]]
