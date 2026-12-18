# Pinned sources and expected checksums for Loyal 6GB on CUDA.
# Sourced by the other scripts. This file only sets variables and runs nothing.
# The commit, the revision and the hashes here are also stated in AGENTS.md and, except the converter hash (REPACK_SHA256),
# in README.md; tests/offline-check.sh compares them.

# --- Base engine: llama.cpp at one exact commit ---
LLAMACPP_URL="https://github.com/ggml-org/llama.cpp.git"
LLAMACPP_COMMIT="1f1e6cb26a478c772d8d1c1d456f62ecd1a3be6c"

# --- LoyalAI's release (model and runtime patch), one exact Hugging Face revision ---
LOYAL_MODEL_REV="0508997ee518ecf7372cddf59200c83a694ab27f"
LOYAL_BASE_URL="https://huggingface.co/LoyalAI/loyal-6gb/resolve/${LOYAL_MODEL_REV}"
LOYAL_PATCH_URL="${LOYAL_BASE_URL}/runtime/llama-cpp-explicit-post.patch"
LOYAL_PATCH_SHA256="ca5c760cb0879a83279f9d0675892b1b8b9e0f7b62a736bb960a87f8784c39b6"
LOYAL_PATCH_BYTES=16336

# --- Original model file (path A, TQ1_0) ---
MODEL_URL="${LOYAL_BASE_URL}/loyal-6gb.gguf"
MODEL_NAME="loyal-6gb.gguf"
MODEL_SHA256="fd6c4ab8bad7bd626b70c14fe139818b2501c54ced96130672afc01aed8ec079"
MODEL_BYTES=6163839520

# --- Repacked file (path B, Q2_0), made locally by repack_q2.py ---
Q2_NAME="loyal-6gb-q2_0-repack.gguf"
Q2_SHA256="5d0d3033f9b829a74b25d1ee2272b0d3b224004d5f5c35605586ccff08e57001"
Q2_BYTES=7874329120

# --- This repository's files ---
TQ1_PATCH_SHA256="867e10d450090511a67775688abee1b920aa481675356c26c53186b3d631ac4b"
Q2_PATCH_SHA256="c179ac79722db3126133635d13108e18aadb38c96d7220786d74f8079bdcab8b"
REPACK_SHA256="e8d1a2d3124cca536157e7de6058dd6fe43c461ec4fc9913510f52995fe85fd3"

# Files that a patch adds as new files (content fixed by the patch itself)
Q2CFG_PATH="ggml/src/ggml-cuda/q2cfg.h"
Q2CFG_SHA256="404ba872b17a6a0946fbeed17ee5936909a95535ed861f600615459768b511e3"
TQ1K_PATH="ggml/src/ggml-cuda/tq1k.cuh"
TQ1K_SHA256="3ea231d2995a34a48ffa843b1ae301a452b1da33033ceba81855d202f6db6e61"

# --- Tested configuration ---
TESTED_COMPUTE_CAP="12.0"
CUDA_ARCH="120"
# Runtime settings for the original TQ1_0 file with tq1.patch. These are the values we measured.
# Without them the patch uses RPW1=4 and RPWN=2, which we did not measure and which was slower on an RTX 5090.
TQ1K_RPW1=1
TQ1K_RPWN=4

# Space needed in the work directory, in GiB (source, build, model, converted file)
NEED_GIB_TQ1=20
NEED_GIB_Q2=30
