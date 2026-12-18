#!/usr/bin/env bash
# Starts llama-server for Loyal 6GB with the flags of our equality runs (-c 81920 -ub 1024; the q2 equality run on the RTX 5090 used -c 132096).
# Our speed tables used the context window named in each table row, and path A on the RTX 5090 used -ub 2048.
# For --variant tq1 it sets GGML_TQ1K_RPW1 and GGML_TQ1K_RPWN. Without them the tq1 patch uses
# RPW1=4 and RPWN=2, which we did not measure and which was slower on an RTX 5090.
# If install.sh recorded a CUDA folder outside PATH (cuda_home= in BUILD-INFO.txt), the server gets that folder's library
# directory in LD_LIBRARY_PATH (this process only).
# The server listens on 127.0.0.1 only. Extra llama-server arguments go after "--".
set -euo pipefail
set -o noclobber

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=pins.sh
. "$SCRIPT_DIR/pins.sh"
# shellcheck source=lib.sh
. "$SCRIPT_DIR/lib.sh"

VARIANT=""
WORK=""
MODEL=""
SERVER_BIN=""
PORT=8080
CTX=81920
DRY_RUN=0
KERNEL="on"
SKIP_HASH=0
EXTRA=()

usage() {
  cat <<'EOF'
Usage: ./scripts/start.sh --variant tq1|q2 --model FILE (--work-dir DIR | --server-bin FILE) [options] [-- extra llama-server args]

  --variant tq1|q2   tq1: original loyal-6gb.gguf with the tq1 build. q2: the repacked Q2_0 file with the q2 build.
  --model FILE       The model file for that variant. Its SHA-256 is checked before the server starts.
  --work-dir DIR     The directory install.sh created (the server is DIR/build/bin/llama-server).
  --server-bin FILE  Use this llama-server binary instead.
  --port N           Port on 127.0.0.1 (default 8080).
  --ctx N            Context window (default 81920, the window of our equality runs except q2 on the RTX 5090, which used 132096; the speed tables used the window named in each row).
  --kernel on|off    tq1 only: off sets GGML_TQ1K=0 and uses LoyalAI's kernel (for a comparison). Default on.
  --skip-model-hash  Do not hash the model again. Use only right after a successful check of this very file (verify.sh does).
  --dry-run          Print the command and environment, start nothing.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --variant)    VARIANT="${2:-}"; shift 2 ;;
    --work-dir)   WORK="${2:-}"; shift 2 ;;
    --model)      MODEL="${2:-}"; shift 2 ;;
    --server-bin) SERVER_BIN="${2:-}"; shift 2 ;;
    --port)       PORT="${2:-}"; shift 2 ;;
    --ctx)        CTX="${2:-}"; shift 2 ;;
    --kernel)     KERNEL="${2:-}"; shift 2 ;;
    --skip-model-hash) SKIP_HASH=1; shift ;;
    --dry-run)    DRY_RUN=1; shift ;;
    -h|--help)    usage; exit 0 ;;
    --)           shift; EXTRA=("$@"); break ;;
    *) usage >&2; die "unknown option: $1" ;;
  esac
done

case "$VARIANT" in tq1|q2) ;; *) usage >&2; die "--variant must be tq1 or q2" ;; esac
[[ -n "$MODEL" && -f "$MODEL" ]] || die "--model must be an existing file"
[[ "$PORT" =~ ^[0-9]+$ && "$CTX" =~ ^[0-9]+$ ]] || die "--port and --ctx must be numbers"
case "$KERNEL" in on|off) ;; *) die "--kernel must be on or off" ;; esac
if [[ "$VARIANT" == q2 && "$KERNEL" == off ]]; then die "--kernel off exists only for tq1; the q2 patch has no runtime switch"; fi
if [[ -z "$SERVER_BIN" ]]; then
  [[ -n "$WORK" ]] || die "give --work-dir or --server-bin"
  SERVER_BIN="$WORK/build/bin/llama-server"
fi
[[ -x "$SERVER_BIN" ]] || die "llama-server not found or not executable: $SERVER_BIN"

# CUDA libraries. If install.sh took CUDA from a folder that is not on PATH, it recorded that folder as cuda_home= in
# BUILD-INFO.txt, and the server then needs the toolkit's library folder on the loader path (otherwise: libcudart.so.13
# not found). We put it in front of LD_LIBRARY_PATH for the server process only; nothing outside this process changes.
# Without --work-dir there is no BUILD-INFO.txt to read: set LD_LIBRARY_PATH yourself in that case.
CUDA_LIBDIR=""
if [[ -n "$WORK" && -f "$WORK/BUILD-INFO.txt" ]]; then
  cuda_home_rec="$(sed -n 's/^cuda_home=//p' "$WORK/BUILD-INFO.txt")"
  if [[ -n "$cuda_home_rec" ]]; then
    for d in "$cuda_home_rec/lib64" "$cuda_home_rec/targets/x86_64-linux/lib"; do
      if [[ -d "$d" ]]; then CUDA_LIBDIR="$d"; break; fi
    done
  fi
fi

if [[ "$VARIANT" == tq1 ]]; then
  want="$MODEL_SHA256"; label="$MODEL_NAME"
else
  want="$Q2_SHA256"; label="$Q2_NAME"
fi
if [[ "$SKIP_HASH" -eq 0 ]]; then check_sha256 "$MODEL" "$want" "$label"; fi

CMD=("$SERVER_BIN" -m "$MODEL" --host 127.0.0.1 --port "$PORT"
     -ngl 99 -fa on -ctk f16 -ctv f16 -c "$CTX" -np 1 -b 2048 -ub 1024
     -t 8 --jinja --reasoning-format deepseek --no-webui --cache-ram 0 -fit off)
if [[ ${#EXTRA[@]} -gt 0 ]]; then CMD+=("${EXTRA[@]}"); fi

if [[ "$VARIANT" == tq1 ]]; then
  K=1; if [[ "$KERNEL" == off ]]; then K=0; fi
  export GGML_TQ1K="$K" GGML_TQ1K_RPW1="$TQ1K_RPW1" GGML_TQ1K_RPWN="$TQ1K_RPWN"
  info "env: GGML_TQ1K=$K GGML_TQ1K_RPW1=$TQ1K_RPW1 GGML_TQ1K_RPWN=$TQ1K_RPWN  (GGML_TQ1K=0 switches the Aktor Lab kernel off)"
else
  info "env: none needed (the q2 patch has no runtime switch)"
fi
if [[ -n "$CUDA_LIBDIR" ]]; then
  case ":${LD_LIBRARY_PATH:-}:" in
    *":$CUDA_LIBDIR:"*) ;;
    *) export LD_LIBRARY_PATH="$CUDA_LIBDIR${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" ;;
  esac
  info "env: LD_LIBRARY_PATH includes $CUDA_LIBDIR (CUDA was taken from outside PATH at install time; this process only)"
fi
info "cmd: ${CMD[*]}"

if [[ "$DRY_RUN" -eq 1 ]]; then exit 0; fi
exec "${CMD[@]}"
