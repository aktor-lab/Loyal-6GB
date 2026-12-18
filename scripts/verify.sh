#!/usr/bin/env bash
# Checks a finished install (see install.sh) and, with --smoke, runs one short request.
#
# Without --smoke it needs no GPU and starts nothing:
#   - this repository's files against SHA256SUMS and the pinned hashes,
#   - the work directory: llama.cpp commit, the patch files that were applied, the other variant's patch is absent,
#   - the built binary (informational marker check),
#   - with --model: size and SHA-256 of the model file for the chosen variant.
# With --smoke it also starts llama-server on 127.0.0.1 (own process, stopped afterwards), sends one greedy
# chat request and checks the answer. For tq1 it repeats the request with the Aktor Lab kernel switched off
# (GGML_TQ1K=0) and requires the same text. The tok/s it prints come from one short request. They are not a benchmark.
#
# Exit codes: 0 all required checks passed, 1 a required check failed, 2 usage error.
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
MODEL=""
SERVER_BIN=""
SMOKE=0
PORT=8089
CTX=8192
WAIT_S=900

usage() {
  cat <<'EOF'
Usage: ./scripts/verify.sh --variant tq1|q2 --work-dir DIR [--model FILE] [--smoke] [--port N] [--ctx N] [--server-bin FILE]

  --work-dir DIR     The directory install.sh created.
  --model FILE       Also check this model file (tq1: loyal-6gb.gguf, q2: the repacked file).
  --smoke            Start llama-server and run one request (needs the GPU and --model).
  --port N           Port for the smoke test (default 8089). The script stops if it is already in use.
  --ctx N            Context window for the smoke test (default 8192).
  --server-bin FILE  Use this llama-server instead of DIR/build/bin/llama-server.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --variant)    VARIANT="${2:-}"; shift 2 ;;
    --work-dir)   WORK="${2:-}"; shift 2 ;;
    --model)      MODEL="${2:-}"; shift 2 ;;
    --smoke)      SMOKE=1; shift ;;
    --port)       PORT="${2:-}"; shift 2 ;;
    --ctx)        CTX="${2:-}"; shift 2 ;;
    --server-bin) SERVER_BIN="${2:-}"; shift 2 ;;
    --wait)       WAIT_S="${2:-}"; shift 2 ;;
    -h|--help)    usage; exit 0 ;;
    *) usage >&2; echo "ERROR: unknown option: $1" >&2; exit 2 ;;
  esac
done
case "$VARIANT" in tq1|q2) ;; *) usage >&2; exit 2 ;; esac
[[ -n "$WORK" && -d "$WORK" ]] || { echo "ERROR: --work-dir must be an existing directory" >&2; exit 2; }
[[ "$SMOKE" -eq 0 || -n "$MODEL" ]] || { echo "ERROR: --smoke needs --model" >&2; exit 2; }
[[ "$PORT" =~ ^[0-9]+$ && "$CTX" =~ ^[0-9]+$ && "$WAIT_S" =~ ^[0-9]+$ ]] || { echo "ERROR: --port, --ctx and --wait must be numbers" >&2; exit 2; }
[[ -n "$SERVER_BIN" ]] || SERVER_BIN="$WORK/build/bin/llama-server"

if [[ "$VARIANT" == tq1 ]]; then
  PATCH_SHA="$TQ1_PATCH_SHA256"; NEW_FILE="$TQ1K_PATH"; NEW_SHA="$TQ1K_SHA256"
  OTHER_NEW_FILE="$Q2CFG_PATH"
  MODEL_WANT="$MODEL_SHA256"; MODEL_SIZE="$MODEL_BYTES"; MODEL_LABEL="$MODEL_NAME"
else
  PATCH_SHA="$Q2_PATCH_SHA256"; NEW_FILE="$Q2CFG_PATH"; NEW_SHA="$Q2CFG_SHA256"
  OTHER_NEW_FILE="$TQ1K_PATH"
  MODEL_WANT="$Q2_SHA256"; MODEL_SIZE="$Q2_BYTES"; MODEL_LABEL="$Q2_NAME"
fi

# These run in a subshell-free way: die() exits the whole script with 1.
info "== 1. Repository files"
verify_sums_file "$ROOT_DIR"
check_sha256 "$ROOT_DIR/patches/$VARIANT.patch" "$PATCH_SHA" "patches/$VARIANT.patch (pinned)"
check_sha256 "$ROOT_DIR/repack_q2.py" "$REPACK_SHA256" "repack_q2.py (pinned)"

info ""
info "== 2. Work directory"
INFO_FILE="$WORK/BUILD-INFO.txt"
[[ -f "$INFO_FILE" ]] || die "missing $INFO_FILE (was this directory made by install.sh?)"
got_variant="$(sed -n 's/^variant=//p' "$INFO_FILE")"
[[ "$got_variant" == "$VARIANT" ]] || die "the work directory was built for variant '$got_variant', not '$VARIANT'"
[[ "$(sed -n 's/^variant_patch_sha256=//p' "$INFO_FILE")" == "$PATCH_SHA" ]] || die "BUILD-INFO records a different patch hash than this repository pins"
[[ "$(sed -n 's/^loyal_patch_sha256=//p' "$INFO_FILE")" == "$LOYAL_PATCH_SHA256" ]] || die "BUILD-INFO records a different LoyalAI patch hash"
head_commit="$(git -C "$WORK/src" rev-parse HEAD)" || die "no git checkout in $WORK/src"
[[ "$head_commit" == "$LLAMACPP_COMMIT" ]] || die "llama.cpp is at $head_commit, expected $LLAMACPP_COMMIT"
info "OK  llama.cpp at $head_commit"
check_sha256 "$WORK/src/$NEW_FILE" "$NEW_SHA" "$NEW_FILE (added by patches/$VARIANT.patch)"
[[ ! -e "$WORK/src/$OTHER_NEW_FILE" ]] || die "$OTHER_NEW_FILE exists: this tree has the other variant's patch. Use one patch per build."
info "OK  the other variant's file $OTHER_NEW_FILE is absent"
if [[ "$VARIANT" == tq1 ]]; then
  grep -qF 'GGML_TQ1K_RPW1' "$WORK/src/ggml/src/ggml-cuda/convert.cu" || die "convert.cu does not carry the tq1 patch"
  grep -qF '#include "tq1k.cuh"' "$WORK/src/ggml/src/ggml-cuda/convert.cu" || die "convert.cu does not include tq1k.cuh"
else
  grep -qF '#include "q2cfg.h"' "$WORK/src/ggml/src/ggml-cuda/mmvq.cu" || die "mmvq.cu does not include q2cfg.h"
fi
info "OK  patched source markers present"

info ""
info "== 3. Built binary (informational)"
if [[ -x "$SERVER_BIN" ]]; then
  info "OK  llama-server present: $SERVER_BIN"
  if [[ "$VARIANT" == tq1 ]]; then
    if find "$WORK/build" -type f \( -name '*.so*' -o -name '*.a' -o -name 'llama-server' \) -exec grep -laF 'GGML_TQ1K_RPW1' {} + >/dev/null 2>&1; then
      info "OK  the build contains the tq1 patch's runtime switch (GGML_TQ1K_RPW1)"
    else
      warn "marker string GGML_TQ1K_RPW1 not found in the build. Inconclusive; the smoke test decides."
    fi
    if command -v cuobjdump >/dev/null 2>&1; then
      lib="$(find "$WORK/build" -type f -name 'libggml-cuda.so*' 2>/dev/null | head -n 1 || true)"
      if [[ -n "$lib" ]]; then
        n="$(cuobjdump -symbols "$lib" 2>/dev/null | grep -c 'tq1k_mmv' || true)"
        info "INFO tq1k_mmv symbols in $(basename "$lib"): $n (more than 0 expected)"
      fi
    fi
  else
    info "INFO the q2 patch leaves no marker in the binary; its configuration is compiled in. The source check above is the proof of the patch, a build that finished is the proof it compiled."
  fi
else
  warn "no built llama-server at $SERVER_BIN; skipped binary checks"
fi

if [[ -n "$MODEL" ]]; then
  info ""
  info "== 4. Model file"
  [[ -f "$MODEL" ]] || die "model file not found: $MODEL"
  check_bytes "$MODEL" "$MODEL_SIZE" "$MODEL_LABEL"
  check_sha256 "$MODEL" "$MODEL_WANT" "$MODEL_LABEL"
fi

if [[ "$SMOKE" -eq 0 ]]; then
  info ""
  info "ALL REQUIRED CHECKS PASSED (no server was started; run with --smoke for the behaviour check)"
  exit 0
fi

# --- smoke test ---
need_cmd curl
need_cmd python3
[[ -x "$SERVER_BIN" ]] || die "no llama-server to start: $SERVER_BIN"

port_in_use() { (exec 3<>"/dev/tcp/127.0.0.1/$1") 2>/dev/null; }
port_in_use "$PORT" && die "port $PORT on 127.0.0.1 is already in use. Pick another with --port. Nothing was started."

SERVER_PID=""
stop_server() {
  if [[ -n "$SERVER_PID" ]] && kill -0 "$SERVER_PID" 2>/dev/null; then
    kill "$SERVER_PID" 2>/dev/null || true
    wait "$SERVER_PID" 2>/dev/null || true
  fi
  SERVER_PID=""
}
trap stop_server EXIT

# run_one KERNEL_STATE -> sets RESULT_TEXT and RESULT_TPS (no subshell, so the server is always stopped by the trap)
RESULT_TEXT=""; RESULT_TPS=""
run_one() {
  local kernel="$1" log body resp i parsed
  log="$WORK/smoke-$VARIANT-kernel-$kernel-$(date +%Y%m%d-%H%M%S).log"
  require_new_path "$log"
  local args=(--variant "$VARIANT" --work-dir "$WORK" --model "$MODEL" --server-bin "$SERVER_BIN" --port "$PORT" --ctx "$CTX" --skip-model-hash)
  if [[ "$VARIANT" == tq1 ]]; then args+=(--kernel "$kernel"); fi
  "$SCRIPT_DIR/start.sh" "${args[@]}" > "$log" 2>&1 &
  SERVER_PID=$!
  for ((i = 0; i < WAIT_S; i++)); do
    if ! kill -0 "$SERVER_PID" 2>/dev/null; then die "llama-server exited early; see $log"; fi
    if curl -fs "http://127.0.0.1:$PORT/health" >/dev/null 2>&1; then break; fi
    sleep 1
  done
  curl -fs "http://127.0.0.1:$PORT/health" >/dev/null 2>&1 || die "llama-server did not become ready within ${WAIT_S}s; see $log"
  body='{"messages":[{"role":"user","content":"What is 12 times 12? Answer with the number only."}],"temperature":0,"seed":42,"max_tokens":64,"chat_template_kwargs":{"enable_thinking":false}}'
  resp="$(curl -fsS --max-time 300 -H 'Content-Type: application/json' -d "$body" "http://127.0.0.1:$PORT/v1/chat/completions")" || die "chat request failed; see $log"
  stop_server
  parsed="$(printf '%s' "$resp" | python3 -I -c '
import json, sys
d = json.load(sys.stdin)
text = d["choices"][0]["message"].get("content") or ""
tps = (d.get("timings") or {}).get("predicted_per_second")
print(text.strip().replace("\t", " ").replace("\n", " ") + "\t" + ("%.1f" % tps if tps else "n/a"))
')" || die "could not read the server's answer"
  RESULT_TEXT="${parsed%%$'\t'*}"
  RESULT_TPS="${parsed##*$'\t'}"
}

info ""
info "== 5. Smoke test (own server on 127.0.0.1:$PORT, context $CTX)"
run_one on
text_on="$RESULT_TEXT"
info "answer (Aktor Lab build): '$text_on'   (one request, ${RESULT_TPS} tok/s, not a benchmark)"
[[ -n "$text_on" ]] || die "empty answer"
SMOKE_WARNINGS=0
if [[ "$text_on" == *144* ]]; then info "OK  answer contains 144"; else SMOKE_WARNINGS=$((SMOKE_WARNINGS + 1)); warn "expected an answer containing 144. Report this, do not change settings to fix it."; fi

if [[ "$VARIANT" == tq1 ]]; then
  run_one off
  info "answer (GGML_TQ1K=0, LoyalAI kernel): '$RESULT_TEXT'   (${RESULT_TPS} tok/s)"
  [[ "$text_on" == "$RESULT_TEXT" ]] || die "the answer differs between our kernel and LoyalAI's kernel. Stop and report."
  info "OK  same text with the kernel on and off (greedy). Our 32-prompt checks found the same."
fi

info ""
if [[ "$SMOKE_WARNINGS" -eq 0 ]]; then
  info "ALL REQUIRED CHECKS PASSED"
else
  info "REQUIRED CHECKS PASSED, BUT $SMOKE_WARNINGS WARNING(S) WERE PRINTED ABOVE. Not a clean pass: the 144 answer is an expectation, not a required result, and it was not met. Report it."
fi
