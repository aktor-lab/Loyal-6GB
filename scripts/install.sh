#!/usr/bin/env bash
# Loyal 6GB on CUDA: builds the pinned llama.cpp with LoyalAI's runtime patch and one Aktor Lab patch.
#
# What it does, in order:
#   1. checks this repository's files against SHA256SUMS and the pinned hashes,
#   2. checks the machine (Linux, one NVIDIA GPU with compute capability 12.0, CUDA, disk space),
#   3. clones llama.cpp at the pinned commit and downloads LoyalAI's runtime patch, hash checked,
#   4. applies LoyalAI's patch, then exactly one patch from this repository,
#   5. builds llama-server with the build flags listed in the README,
#   6. only if you ask: downloads or reuses the original model file (hash checked) and, for path B,
#      converts it with repack_q2.py into a NEW file (size and hash checked).
# It never uses sudo, never changes system settings, never overwrites or deletes an existing path,
# and fetches only from the pinned sources in scripts/pins.sh.
set -euo pipefail
set -o noclobber

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=pins.sh
. "$SCRIPT_DIR/pins.sh"
# shellcheck source=lib.sh
. "$SCRIPT_DIR/lib.sh"

VARIANT=""
WORK=""
MODEL_FILE=""
DOWNLOAD_MODEL=0
CREATE_VENV=0
PYTHON_BIN="python3"
JOBS=4
ALLOW_UNTESTED=0
DRY_RUN=0
NO_BUILD=0
CUDA_HOME_OPT=""
CUDA_FROM=""

usage() {
  cat <<'EOF'
Usage: ./scripts/install.sh --variant tq1|q2 [options]

  --variant tq1   Path A: original TQ1_0 file (loyal-6gb.gguf) with patches/tq1.patch
  --variant q2    Path B: you repack the original into Q2_0 with repack_q2.py and use patches/q2.patch

Options:
  --work-dir DIR        New directory for source, build and files. It must not exist.
                        Default: ./work/<variant>-<date and time> inside this repository; the default
                        parent ./work is created if it is missing. An explicit --work-dir needs an existing parent.
  --model-file FILE     Use your existing copy of loyal-6gb.gguf (read only, SHA-256 checked).
  --download-model      Download loyal-6gb.gguf (6.16 GB) from the pinned Hugging Face revision.
  --create-venv         Path B only: create a Python venv in the work directory and install the
                        checkout's gguf-py with its declared dependencies (the converter needs numpy,
                        tqdm, pyyaml, requests) from PyPI. This is the only step that fetches
                        unpinned packages.
  --python PATH         Python 3.10+ interpreter for the converter (default: python3).
  --jobs N              Parallel build jobs (default: 4).
  --no-build            Prepare and patch the source tree, but do not compile.
  --cuda-home DIR       CUDA toolkit directory (the one with bin/nvcc), for a toolkit whose bin folder is not on PATH.
                        Without it, and with no nvcc on PATH, the installer looks in $CUDA_HOME, $CUDA_PATH, /usr/local/cuda,
                        /opt/cuda and /usr/local/cuda-<version>. It only changes PATH of this one run.
  --allow-untested-gpu  Continue on a GPU other than compute capability 12.0. Untested. Not for agents.
  --dry-run             Check this repository's files, print the plan, change nothing, use no network.
  -h, --help            Show this help.

Without --model-file or --download-model no model file is touched and path B stops after the build.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --variant)            VARIANT="${2:-}"; shift 2 ;;
    --work-dir)           WORK="${2:-}"; shift 2 ;;
    --model-file)         MODEL_FILE="${2:-}"; shift 2 ;;
    --download-model)     DOWNLOAD_MODEL=1; shift ;;
    --create-venv)        CREATE_VENV=1; shift ;;
    --python)             PYTHON_BIN="${2:-}"; shift 2 ;;
    --jobs)               JOBS="${2:-}"; shift 2 ;;
    --no-build)           NO_BUILD=1; shift ;;
    --cuda-home)          CUDA_HOME_OPT="${2:-}"; shift 2 ;;
    --allow-untested-gpu) ALLOW_UNTESTED=1; shift ;;
    --dry-run)            DRY_RUN=1; shift ;;
    -h|--help)            usage; exit 0 ;;
    *) usage >&2; die "unknown option: $1" ;;
  esac
done

case "$VARIANT" in
  tq1|q2) ;;
  *) usage >&2; die "--variant must be tq1 or q2" ;;
esac
[[ "$JOBS" =~ ^[0-9]+$ && "$JOBS" -ge 1 ]] || die "--jobs must be a positive number"
[[ -z "$MODEL_FILE" || "$DOWNLOAD_MODEL" -eq 0 ]] || die "use either --model-file or --download-model, not both"
if [[ "$CREATE_VENV" -eq 1 && "$VARIANT" != q2 ]]; then die "--create-venv is only for --variant q2"; fi

if [[ "$(id -u)" -eq 0 ]]; then die "do not run as root; this installer needs no root rights"; fi

if [[ "$VARIANT" == tq1 ]]; then
  PATCH_SHA="$TQ1_PATCH_SHA256"; NEW_FILE="$TQ1K_PATH"; NEW_SHA="$TQ1K_SHA256"; NEED_GIB="$NEED_GIB_TQ1"
else
  PATCH_SHA="$Q2_PATCH_SHA256"; NEW_FILE="$Q2CFG_PATH"; NEW_SHA="$Q2CFG_SHA256"; NEED_GIB="$NEED_GIB_Q2"
fi

# 1. This repository's own files
info "== Step 1: repository files"
verify_sums_file "$ROOT_DIR"
check_sha256 "$ROOT_DIR/patches/$VARIANT.patch" "$PATCH_SHA" "patches/$VARIANT.patch (pinned)"
check_sha256 "$ROOT_DIR/repack_q2.py" "$REPACK_SHA256" "repack_q2.py (pinned)"

WORK_IS_DEFAULT=0
if [[ -z "$WORK" ]]; then
  WORK="$ROOT_DIR/work/$VARIANT-$(date +%Y%m%d-%H%M%S)"
  WORK_IS_DEFAULT=1
fi
case "$WORK" in /*) ;; *) WORK="$PWD/$WORK" ;; esac
require_new_path "$WORK"
if [[ -n "$MODEL_FILE" ]]; then
  [[ -f "$MODEL_FILE" ]] || die "--model-file is not a file: $MODEL_FILE"
  case "$MODEL_FILE" in /*) ;; *) MODEL_FILE="$PWD/$MODEL_FILE" ;; esac
fi

if [[ "$DRY_RUN" -eq 1 ]]; then
  info ""
  info "== Dry run: nothing was changed and nothing was downloaded. Plan:"
  info "  variant            $VARIANT"
  info "  work directory     $WORK (new)"
  info "  llama.cpp          $LLAMACPP_URL @ $LLAMACPP_COMMIT"
  info "  LoyalAI patch      $LOYAL_PATCH_URL"
  info "                     sha256 $LOYAL_PATCH_SHA256"
  info "  then               patches/$VARIANT.patch (sha256 $PATCH_SHA)"
  info "  build flags        -DCMAKE_BUILD_TYPE=Release -DGGML_CUDA=ON -DCMAKE_CUDA_ARCHITECTURES=$CUDA_ARCH -DGGML_NATIVE=OFF -DLLAMA_CURL=OFF -DLLAMA_USE_PREBUILT_UI=OFF"
  if [[ -n "$MODEL_FILE" ]]; then info "  model              reuse $MODEL_FILE (sha256 $MODEL_SHA256)"; fi
  if [[ "$DOWNLOAD_MODEL" -eq 1 ]]; then info "  model              download $MODEL_URL"; fi
  if [[ "$VARIANT" == q2 ]]; then info "  converter output   $WORK/$Q2_NAME ($Q2_BYTES bytes, sha256 $Q2_SHA256)"; fi
  exit 0
fi

# 2. Machine checks
info ""
info "== Step 2: machine"
[[ "$(uname -s)" == Linux ]] || die "this installer supports Linux only (tested: Linux with CUDA)"
for t in git curl cmake nvidia-smi awk df; do need_cmd "$t"; done
need_cmd c++
# nvcc: on PATH, or from --cuda-home, or from the usual CUDA folders. Only PATH of this process changes; no system setting.
if [[ -n "$CUDA_HOME_OPT" ]]; then
  [[ -d "$CUDA_HOME_OPT" ]] || die "--cuda-home $CUDA_HOME_OPT is not a directory. Stop."
  # An absolute path, so that BUILD-INFO.txt (read later by start.sh from any directory) and PATH do not depend on the current directory.
  CUDA_HOME_OPT="$(cd "$CUDA_HOME_OPT" && pwd)"
  [[ -x "$CUDA_HOME_OPT/bin/nvcc" ]] || die "--cuda-home $CUDA_HOME_OPT has no executable bin/nvcc. Stop."
  CUDA_FROM="$CUDA_HOME_OPT"
elif ! command -v nvcc >/dev/null 2>&1; then
  CUDA_FROM="$(find_nvcc_dir || true)"
  [[ -n "$CUDA_FROM" ]] || die "required tool not found: nvcc (not on PATH and not in the usual CUDA folders).
Fix: put your CUDA toolkit's bin directory on PATH (for example: export PATH=/usr/local/cuda/bin:\$PATH)
or pass --cuda-home DIR (the directory that contains bin/nvcc). Nothing was created. Stop."
fi
if [[ -n "$CUDA_FROM" ]]; then
  PATH="$CUDA_FROM/bin:$PATH"; export PATH
  info "nvcc from $CUDA_FROM/bin (used for this run only; PATH of this process, no system setting changed)"
fi
need_cmd nvcc
# Make the selected toolkit's real runtime libraries available to tools launched
# by this installer (notably the linker resolving CUDA shared-library deps).
# This is process-local, preserves existing entries, and never selects stubs.
CUDA_LIBDIRS=()
if [[ -n "$CUDA_FROM" ]]; then
  for d in "$CUDA_FROM/lib64" "$CUDA_FROM/targets/x86_64-linux/lib"; do
    if [[ -d "$d" ]]; then
      case ":${LD_LIBRARY_PATH:-}:" in
        *":$d:"*) ;;
        *) CUDA_LIBDIRS+=("$d") ;;
      esac
    fi
  done
fi
if [[ ${#CUDA_LIBDIRS[@]} -gt 0 ]]; then
  CUDA_LD_PREFIX="$(IFS=:; printf '%s' "${CUDA_LIBDIRS[*]}")"
  export LD_LIBRARY_PATH="$CUDA_LD_PREFIX${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
  info "LD_LIBRARY_PATH includes selected CUDA toolkit runtime libraries for this install process"
fi
info "nvcc:  $(nvcc --version | tail -n 1)"
info "tested with CUDA 13.3 and GCC 14.2; other versions are untested"

ARCH="$CUDA_ARCH"
caps="$(nvidia-smi --query-gpu=name,compute_cap --format=csv,noheader 2>/dev/null)" || die "nvidia-smi failed; no usable NVIDIA driver found"
[[ -n "$caps" ]] || die "nvidia-smi lists no GPU"
info "GPUs:"
printf '  %s\n' "$caps"
if grep -q ", $TESTED_COMPUTE_CAP\$" <<<"$caps"; then
  other="$(grep -vc ", $TESTED_COMPUTE_CAP\$" <<<"$caps" || true)"
  if [[ "$other" -gt 0 ]]; then
    warn "$other GPU(s) with another compute capability are present. Only compute capability $TESTED_COMPUTE_CAP is tested. Start the server on a tested GPU (CUDA_VISIBLE_DEVICES)."
  fi
elif [[ "$ALLOW_UNTESTED" -eq 1 ]]; then
  first_cap="$(head -n 1 <<<"$caps" | awk -F', ' '{print $2}')"
  ARCH="${first_cap/./}"
  [[ "$ARCH" =~ ^[0-9]+$ ]] || die "cannot read the compute capability: $first_cap"
  warn "UNTESTED GPU (compute capability $first_cap). This release is tested only on $TESTED_COMPUTE_CAP. Building for architecture $ARCH at your own risk."
else
  die "no GPU with compute capability $TESTED_COMPUTE_CAP found. This release is tested only on that (RTX 5060 Ti, RTX 5090).
Stop. Do not work around this."
fi

parent="$(dirname "$WORK")"
space_dir="$parent"
MAKE_DEFAULT_PARENT=0
if [[ ! -d "$parent" ]]; then
  # Only the default location may create its parent (./work in this repository, ignored by git).
  # An explicit --work-dir keeps the strict rule: its parent must already exist.
  if [[ "$WORK_IS_DEFAULT" -eq 1 && "$parent" == "$ROOT_DIR/work" && ! -e "$parent" && ! -L "$parent" ]]; then
    MAKE_DEFAULT_PARENT=1
    space_dir="$ROOT_DIR"
  else
    die "parent directory of the work directory does not exist (or is not a directory): $parent"
  fi
fi
free="$(free_gib "$space_dir")"
[[ "$free" -ge "$NEED_GIB" ]] || die "not enough free disk space in $space_dir: ${free} GiB free, ${NEED_GIB} GiB needed"
info "disk:  ${free} GiB free in $space_dir (need $NEED_GIB)"

if [[ -n "$MODEL_FILE" ]]; then
  info ""
  info "== Checking your model file (read only)"
  check_bytes "$MODEL_FILE" "$MODEL_BYTES" "$MODEL_NAME"
  check_sha256 "$MODEL_FILE" "$MODEL_SHA256" "$MODEL_NAME (LoyalAI revision ${LOYAL_MODEL_REV:0:8})"
fi

PY=""
if [[ "$VARIANT" == q2 && ( -n "$MODEL_FILE" || "$DOWNLOAD_MODEL" -eq 1 ) ]]; then
  need_cmd "$PYTHON_BIN"
  "$PYTHON_BIN" -I -c 'import sys; sys.exit(0 if sys.version_info >= (3, 10) else 1)' || die "Python 3.10 or later is required for the converter"
  if [[ "$CREATE_VENV" -eq 0 ]]; then
    "$PYTHON_BIN" -I -c 'import numpy, tqdm, yaml, requests' 2>/dev/null \
      || die "the converter needs numpy, tqdm, pyyaml and requests in $PYTHON_BIN. Install them yourself, pass --python for an interpreter that has them, or pass --create-venv."
  fi
  PY="$PYTHON_BIN"
fi

# 3. Sources
info ""
info "== Step 3: pinned sources into $WORK"
if [[ "$MAKE_DEFAULT_PARENT" -eq 1 ]]; then
  mkdir -- "$parent"
  info "created $parent (default location, ignored by git)"
fi
mkdir -- "$WORK"
mkdir -- "$WORK/dl"
git clone --quiet --filter=blob:none --no-checkout -- "$LLAMACPP_URL" "$WORK/src"
git -C "$WORK/src" -c advice.detachedHead=false checkout --quiet --detach "$LLAMACPP_COMMIT"
head_commit="$(git -C "$WORK/src" rev-parse HEAD)"
[[ "$head_commit" == "$LLAMACPP_COMMIT" ]] || die "llama.cpp HEAD is $head_commit, expected $LLAMACPP_COMMIT. Stop."
info "OK  llama.cpp at $head_commit"
[[ -z "$(git -C "$WORK/src" status --porcelain)" ]] || die "the fresh checkout is not clean. Stop."

fetch_verified "$LOYAL_PATCH_URL" "$WORK/dl/loyal.patch" "$LOYAL_PATCH_SHA256" "LoyalAI runtime patch"
check_bytes "$WORK/dl/loyal.patch" "$LOYAL_PATCH_BYTES" "LoyalAI runtime patch"

# 4. Patches, in this order: LoyalAI first, then ours
info ""
info "== Step 4: apply patches"
git -C "$WORK/src" apply --check "$WORK/dl/loyal.patch" || die "LoyalAI patch does not apply cleanly. Stop."
git -C "$WORK/src" apply "$WORK/dl/loyal.patch"
check_sha256 "$ROOT_DIR/patches/$VARIANT.patch" "$PATCH_SHA" "patches/$VARIANT.patch (re-check before use)"
git -C "$WORK/src" apply --check "$ROOT_DIR/patches/$VARIANT.patch" || die "patches/$VARIANT.patch does not apply cleanly. Stop."
git -C "$WORK/src" apply "$ROOT_DIR/patches/$VARIANT.patch"
check_sha256 "$WORK/src/$NEW_FILE" "$NEW_SHA" "$NEW_FILE (added by patches/$VARIANT.patch)"

# 5. Build
BIN="$WORK/build/bin/llama-server"
if [[ "$NO_BUILD" -eq 1 ]]; then
  info ""
  info "== Step 5: skipped (--no-build)"
else
  info ""
  info "== Step 5: build (this takes a while)"
  cmake -S "$WORK/src" -B "$WORK/build" \
    -DCMAKE_BUILD_TYPE=Release -DGGML_CUDA=ON -DCMAKE_CUDA_ARCHITECTURES="$ARCH" \
    -DGGML_NATIVE=OFF -DLLAMA_CURL=OFF -DLLAMA_USE_PREBUILT_UI=OFF
  cmake --build "$WORK/build" --parallel "$JOBS" --target llama-server
  [[ -x "$BIN" ]] || die "build finished but $BIN is missing"
  info "OK  built $BIN"
fi

# 6. Model
MODEL_IN=""
if [[ "$DOWNLOAD_MODEL" -eq 1 ]]; then
  info ""
  info "== Step 6: model download (6.16 GB)"
  fetch_verified "$MODEL_URL" "$WORK/$MODEL_NAME" "$MODEL_SHA256" "$MODEL_NAME"
  check_bytes "$WORK/$MODEL_NAME" "$MODEL_BYTES" "$MODEL_NAME"
  MODEL_IN="$WORK/$MODEL_NAME"
elif [[ -n "$MODEL_FILE" ]]; then
  MODEL_IN="$MODEL_FILE"
fi

MODEL_USE=""
if [[ -n "$MODEL_IN" ]]; then
  if [[ "$VARIANT" == tq1 ]]; then
    MODEL_USE="$MODEL_IN"
  else
    info ""
    info "== Step 6b: repack to Q2_0 (lossless; needs RAM for the tensors and $((Q2_BYTES / 1000000000)) GB of disk)"
    if [[ "$CREATE_VENV" -eq 1 ]]; then
      "$PYTHON_BIN" -m venv "$WORK/.venv"
      "$WORK/.venv/bin/python" -m pip install --quiet "$WORK/src/gguf-py"
      PY="$WORK/.venv/bin/python"
    fi
    OUT="$WORK/$Q2_NAME"
    require_new_path "$OUT"
    "$PY" -I "$ROOT_DIR/repack_q2.py" "$MODEL_IN" "$OUT" "$WORK/src/gguf-py"
    check_bytes "$OUT" "$Q2_BYTES" "$Q2_NAME"
    check_sha256 "$OUT" "$Q2_SHA256" "$Q2_NAME (repacked)"
    MODEL_USE="$OUT"
  fi
fi

# Record what was built, so verify.sh can check it later
INFO_FILE="$WORK/BUILD-INFO.txt"
{
  echo "variant=$VARIANT"
  echo "llamacpp_commit=$head_commit"
  echo "loyal_patch_sha256=$LOYAL_PATCH_SHA256"
  echo "variant_patch_sha256=$PATCH_SHA"
  echo "cuda_arch=$ARCH"
  echo "cuda_home=$CUDA_FROM"
  echo "built=$([[ "$NO_BUILD" -eq 1 ]] && echo no || echo yes)"
  echo "model_path=$MODEL_USE"
} > "$INFO_FILE"

info ""
info "== Done. Next steps"
info "  Check the result:  ./scripts/verify.sh --variant $VARIANT --work-dir \"$WORK\"${MODEL_USE:+ --model \"$MODEL_USE\"}"
if [[ -n "$MODEL_USE" ]]; then
  info "  Start the server:  ./scripts/start.sh --variant $VARIANT --work-dir \"$WORK\" --model \"$MODEL_USE\""
else
  info "  No model file was prepared. Rerun with --model-file or --download-model into a new work directory,"
  info "  or prepare the model yourself as described in README.md."
fi
if [[ -n "$CUDA_FROM" ]]; then
  info "  CUDA was taken from $CUDA_FROM, which is not on your PATH. The folder is recorded in BUILD-INFO.txt, and start.sh"
  info "  (and verify.sh --smoke, which starts the server through start.sh) put its library folder in front of LD_LIBRARY_PATH for the server"
  info "  process only (nothing else is changed). This lookup has so far been checked offline only, not on a GPU."
fi
if [[ "$VARIANT" == tq1 ]]; then
  info "  start.sh sets GGML_TQ1K_RPW1=$TQ1K_RPW1 and GGML_TQ1K_RPWN=$TQ1K_RPWN. Without them the patch is slower than what we measured."
fi
