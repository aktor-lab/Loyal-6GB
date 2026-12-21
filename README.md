<div align="center">
  <img src="assets/preview-banner.png" width="100%" alt="Loyal 6GB on CUDA — llama.cpp kernels for the RTX 5060 Ti 16 GB and RTX 5090" />
  <br /><br />

  <a href="https://aktorlab.com"><img src="https://img.shields.io/badge/aktorlab.com-0A0A0C?style=for-the-badge" alt="aktorlab.com" /></a>
  <a href="https://huggingface.co/LoyalAI/loyal-6gb"><img src="https://img.shields.io/badge/Hugging_Face-Loyal_6GB-FF4D00?style=for-the-badge&amp;logo=huggingface&amp;logoColor=white" alt="Loyal 6GB on Hugging Face" /></a>
  <a href="https://x.com/AktorLab"><img src="https://img.shields.io/badge/@AktorLab-F4F4F6?style=for-the-badge&amp;logo=x&amp;logoColor=0A0A0C" alt="@AktorLab" /></a>
  <a href="https://x.com/niklaslenz_ai"><img src="https://img.shields.io/badge/@niklaslenz__ai-F4F4F6?style=for-the-badge&amp;logo=x&amp;logoColor=0A0A0C" alt="@niklaslenz_ai" /></a>
  <a href="https://x.com/lasse_ai"><img src="https://img.shields.io/badge/@lasse__ai-F4F4F6?style=for-the-badge&amp;logo=x&amp;logoColor=0A0A0C" alt="@lasse_ai" /></a>
  <a href="https://github.com/aktor-lab/aktor-verify"><img src="https://img.shields.io/badge/aktor--verify-Tool-0A0A0C?style=for-the-badge" alt="aktor-verify tool" /></a>
</div>

# Loyal 6GB on CUDA

Run [LoyalAI’s Loyal 6GB](https://huggingface.co/LoyalAI/loyal-6gb) locally with [llama.cpp](https://github.com/ggml-org/llama.cpp). Our CUDA patch increased decode speed on the original TQ1_0 model from **24.4 to 43.0 tok/s** on the RTX 5060 Ti and **72.8 to 112.5 tok/s** on the RTX 5090.

Both comparisons used the same [earlier DFlash2 drafter](#optional-drafter). The quick start runs without a drafter. [See the benchmarks](#measured-speed) for the exact setups.

By [Niklas Lenz (Nipale-ai)](https://github.com/Nipale-ai) and [Lasse (Maxrio9)](https://github.com/Maxrio9) at **Aktor Lab**.

## Quick Start

**Tested on** Linux with an RTX 5060 Ti 16 GB or RTX 5090 (`sm_120`), CUDA 13.3 and GCC 14.2. You need Git, curl, CMake, `nvcc`, Python 3 and 20 GiB of free disk space. [Requirements](#requirements-and-downloads) · [Use a coding agent](#option-2-install-with-your-coding-agent-copy-paste-prompt)

### Option 1: Install and run

Run these commands in Bash on an idle GPU. The installer builds llama.cpp and downloads the original 6.16 GB model.

```bash
git clone https://github.com/aktor-lab/Loyal-6GB.git && cd Loyal-6GB &&
./scripts/install.sh --variant tq1 --work-dir loyal-build.tq1 --download-model
```

Check the build and model. The smoke test briefly uses the GPU and port 8089.

```bash
./scripts/verify.sh --smoke --variant tq1 --work-dir loyal-build.tq1 --model loyal-build.tq1/loyal-6gb.gguf
```

When the last line says **ALL REQUIRED CHECKS PASSED**, start the local server.

```bash
./scripts/start.sh --variant tq1 --work-dir loyal-build.tq1 --model loyal-build.tq1/loyal-6gb.gguf
```

From a second terminal, send your first request to the OpenAI-compatible endpoint.

```bash
curl -fsS http://127.0.0.1:8080/v1/chat/completions \
  -H 'Content-Type: application/json' \
  -d '{"messages":[{"role":"user","content":"What is 12 times 12?"}],"max_tokens":64,"chat_template_kwargs":{"enable_thinking":false}}'
```

Already have the model? [Reuse your file](#requirements-and-downloads) or [try the Q2_0 repack](#q2_0-repack).

### Option 2: Install with Your Coding Agent (Copy-Paste Prompt)

Paste this into **Claude Code, Codex, Cursor, Antigravity or OpenCode**.

```text
Set up https://github.com/aktor-lab/Loyal-6GB using AGENTS.md and scripts/pins.sh.
Check Linux, CUDA, GPU and free disk first. Stop if the GPU is unsupported,
space is insufficient or a checksum fails. Never use sudo, change system
settings or overwrite files. Use TQ1 (20 GiB) unless I request Q2 (30 GiB).
Run ./scripts/install.sh with --model-file for an existing loyal-6gb.gguf
or --download-model otherwise. Run ./scripts/verify.sh, then
./scripts/verify.sh --smoke on the idle GPU. Stop and report any warning.
Only after a clean pass, start the server with ./scripts/start.sh.
Report the GPU, llama.cpp commit, model SHA-256 and verification result.
```

## Measured speed

Decode speed in tokens per second for one request at a time. All DFlash2 results used the [earlier drafter file](#optional-drafter) (`1a25c568…`). We have no speed measurements for its replacement (`d169ad33…`). Short prompt, 512 output tokens, thinking off, seed 42, sampling settings from LoyalAI's model card (not greedy), KV cache f16, one slot, same flags and same file on both sides of every comparison, builds from the same llama.cpp commit. Each cell is the mean of two passes unless marked. Results depend on the GPU, clocks, context and drafter settings.

**Path A, `tq1.patch`, original TQ1_0 file, measured with `RPW1=1` `RPWN=4`.** Both columns with a drafter use the same DFlash2 drafter (3 draft tokens). We did not measure the patch without a drafter in a matched series.

| GPU | Context | LoyalAI alone | LoyalAI + drafter | Patched + drafter | Change with drafter |
|---|---:|---:|---:|---:|---:|
| RTX 5060 Ti 16 GB | 98,304 | 30.9 | 24.4 | **43.0** | +77% |
| RTX 5090 | 132,096 | 86.3 | 72.8 | **112.5** | +54% |

The percentage compares the two columns with the same drafter. All speeds are in tokens per second.

On the RTX 5090, a clean rebuild matched the measured TQ1 build on [32 prompts](#what-we-verified).

**Path B, `q2.patch`, repacked Q2_0 file.**

| GPU | Context | Drafter | Unpatched Q2_0 | Patched Q2_0 | Change |
|---|---:|:---:|---:|---:|---:|
| RTX 5060 Ti 16 GB | 81,920 | Off | 43.00 | **45.23** | +5.2% |
| RTX 5060 Ti 16 GB | 81,920 | On | 61.24 | **69.58** | +13.6% |
| RTX 5090 | 132,096 | Off | 120.25 | **123.65** | +2.8% |
| RTX 5090 | 132,096 | On | 163.84 | **168.96** | +3.1% (inconclusive) |

Speeds are in tokens per second. We ran each setup once on the RTX 5060 Ti and twice in A-B-B-A order on the RTX 5090. **The 3.1% difference on the RTX 5090 with the drafter is not a proven gain.**

On both cards the unpatched baseline figures (43.00 and 61.24 on the RTX 5060 Ti, 120.25 and 163.84 on the RTX 5090) come from a build of the same llama.cpp commit that also carried our TQ1_0 addition (unused for a Q2_0 file). On the RTX 5060 Ti both sides are single runs, not interleaved. The two drafter figures are single runs; repeat runs of the unpatched side with the drafter gave 61.19 and 63.38, so read the gain as roughly 10 to 14%. On the RTX 5090 the runs with a drafter vary by up to 7% within one side, and the 95% interval of the difference includes zero. The RTX 5090 in this series ran at its 450 W power limit; we changed no clock or power setting for any of these runs. Prefill speed did not change measurably in the 5090 q2 series (+0.04% at a 32K prompt, no drafter).

Numbers are decode speed only. We make no claim about quality beyond the [equality checks](#what-we-verified).

## Requirements and downloads

- **Hardware.** We tested Linux, CUDA 13.3, GCC 14.2 and two NVIDIA Blackwell GPUs with compute capability 12.0. Other GPUs, DGX Spark, Mac, Windows, other CUDA versions and combining both patches in one build are untested. Use one patch per build.
- **Multiple GPUs.** By default the installer stops if no GPU has compute capability 12.0. On a mixed system it can build for 12.0 and issue a warning. Select a tested GPU with `CUDA_VISIBLE_DEVICES` before verification or startup. Those scripts do not check the GPU.
- **CUDA toolkit.** You need a C++ compiler and `nvcc`. If `nvcc` is missing from `PATH`, the installer checks `$CUDA_HOME`, `$CUDA_PATH`, `/usr/local/cuda`, `/opt/cuda` and versioned CUDA directories. For a specific toolkit, pass `--cuda-home DIR` where `DIR/bin/nvcc` exists. This also helps if the server cannot find `libcudart.so.13`. The scripts use the recorded toolkit’s library path for their own processes only.
- **Files.** This independent Aktor Lab project ships patches, a converter and scripts. LoyalAI and llama.cpp maintain their own releases. No model or drafter weights are included. The installer needs internet access to fetch the [pinned llama.cpp commit](scripts/pins.sh) and LoyalAI’s runtime patch. It checks the commit and verifies the patch and model by SHA-256 before use. Stop on any mismatch.
- **Local model.** Replace `--download-model` with `--model-file /absolute/path/to/loyal-6gb.gguf`. For TQ1, also use that same path after `--model` in both commands. The installer reads the file in place.
- **Work directory.** Run as a regular user. Each install needs a new directory. For another run, omit `--work-dir` to create a timestamped directory under `work/` and use the exact paths printed by the installer. Add `--dry-run` to check the repository and preview the plan without downloading or building anything.

### Q2_0 repack

Path B converts the original file to Q2_0. It needs **30 GiB free**, enough host RAM for conversion and Python 3.10+ with venv support. The flag `--create-venv` installs the checkout’s `gguf-py` and pulls unpinned dependencies from PyPI, including `numpy`, `tqdm`, `pyyaml` and `requests`. The Q2 kernel has no runtime switch. [Repacking preserves the weights](#what-we-verified), but the different arithmetic can change generated text.

From the cloned repository, with the GPU idle, run this instead of the TQ1 setup.

```bash
./scripts/install.sh --variant q2 --work-dir loyal-build.q2 --download-model --create-venv &&
./scripts/verify.sh --smoke --variant q2 --work-dir loyal-build.q2 --model loyal-build.q2/loyal-6gb-q2_0-repack.gguf
```

After **ALL REQUIRED CHECKS PASSED**, start the Q2 server.

```bash
./scripts/start.sh --variant q2 --work-dir loyal-build.q2 --model loyal-build.q2/loyal-6gb-q2_0-repack.gguf
```

## Settings that matter

**Path A (TQ1_0): start the server with `GGML_TQ1K_RPW1=1` and `GGML_TQ1K_RPWN=4`.** These are the values we measured with. Without them the patch uses `RPW1=4` and `RPWN=2`: the output stays the same, but those defaults are not what we measured. `scripts/start.sh` sets both. `GGML_TQ1K=0` switches the patch's kernel off and returns to LoyalAI's kernel.

**Path B (Q2_0):** nothing to set. The patch has no runtime switch.

The rest of the command line is what `scripts/start.sh` runs: `-ngl 99 -fa on -ctk f16 -ctv f16 -c 81920 -np 1 -b 2048 -ub 1024 -t 8 --jinja --reasoning-format deepseek --no-webui --cache-ram 0 -fit off`. The server listens on `127.0.0.1` only.

These exact flags were used in our 32-prompt equality runs (with `-c 81920`, except the `q2.patch` run on the RTX 5090, which used `-c 132096`) and in the path B speed runs on the RTX 5060 Ti. The other speed runs used the context window named in each row of the speed tables, and the path A runs on the RTX 5090 used `-ub 2048` instead of `-ub 1024`; the other listed flags were the same. The speed-run servers also passed `--metrics` and the sampling options of LoyalAI's model card (`--temp 1.0 --top-p 0.95 --top-k 20 --min-p 0 --presence-penalty 1.5`); the equality-run servers passed neither, and `start.sh` passes neither.

---

## Manual build and run

Run the blocks in order in one Bash shell on Linux, starting in this repository. Choose `tq1` or `q2` in the first line.

```bash
set -euo pipefail
variant=tq1                      # or: q2
repo="$PWD"
./scripts/install.sh --dry-run --variant "$variant"    # checks this repository's files and prints the plan
work=$(mktemp -d "$PWD/loyal-build.XXXXXXXX")
cd "$work"
rev=1f1e6cb26a478c772d8d1c1d456f62ecd1a3be6c
model_rev=0508997ee518ecf7372cddf59200c83a694ab27f
origin="https://huggingface.co/LoyalAI/loyal-6gb/resolve/$model_rev"
if [[ "$variant" == tq1 ]]; then
  patch_sha=867e10d450090511a67775688abee1b920aa481675356c26c53186b3d631ac4b
  added=ggml/src/ggml-cuda/tq1k.cuh
  added_sha=3ea231d2995a34a48ffa843b1ae301a452b1da33033ceba81855d202f6db6e61
else
  patch_sha=c179ac79722db3126133635d13108e18aadb38c96d7220786d74f8079bdcab8b
  added=ggml/src/ggml-cuda/q2cfg.h
  added_sha=404ba872b17a6a0946fbeed17ee5936909a95535ed861f600615459768b511e3
fi
git clone --filter=blob:none --no-checkout https://github.com/ggml-org/llama.cpp.git src
git -C src checkout --detach "$rev"
test "$(git -C src rev-parse HEAD)" = "$rev"                      # must print nothing and succeed
curl -fL "$origin/runtime/llama-cpp-explicit-post.patch" -o loyal.patch
echo "ca5c760cb0879a83279f9d0675892b1b8b9e0f7b62a736bb960a87f8784c39b6  loyal.patch" | sha256sum -c -
git -C src apply --check "$work/loyal.patch" && git -C src apply "$work/loyal.patch"      # LoyalAI's patch first
echo "$patch_sha  $repo/patches/$variant.patch" | sha256sum -c -
git -C src apply --check "$repo/patches/$variant.patch" && git -C src apply "$repo/patches/$variant.patch"
echo "$added_sha  src/$added" | sha256sum -c -                      # the file the patch adds
cmake -S src -B build -DCMAKE_BUILD_TYPE=Release -DGGML_CUDA=ON \
  -DCMAKE_CUDA_ARCHITECTURES=120 -DGGML_NATIVE=OFF \
  -DLLAMA_CURL=OFF -DLLAMA_USE_PREBUILT_UI=OFF
cmake --build build --parallel 4 --target llama-server
```

The flag stays `120`. For this llama.cpp commit CMake turns it into `120a` itself (its log says `Replacing 120 in CMAKE_CUDA_ARCHITECTURES with 120a`), so the build is for `120a`; both installation tests built that way.

Prepare the model. The converter reads the `gguf-py` source in the checkout above and needs space for a 7,874,329,120-byte output and enough host RAM for the converted tensors (we did not measure the peak). Use a new destination file each time; the converter refuses to overwrite.

```bash
curl -fL "$origin/loyal-6gb.gguf" -o loyal-6gb.gguf
echo "fd6c4ab8bad7bd626b70c14fe139818b2501c54ced96130672afc01aed8ec079  loyal-6gb.gguf" | sha256sum -c -
model="$work/loyal-6gb.gguf"
if [[ "$variant" == q2 ]]; then
  python3 -m venv .venv
  .venv/bin/python -m pip install ./src/gguf-py
  model="$work/loyal-6gb-q2_0-repack.gguf"
  test ! -e "$model"
  .venv/bin/python "$repo/repack_q2.py" loyal-6gb.gguf "$model" "$work/src/gguf-py"
  echo "5d0d3033f9b829a74b25d1ee2272b0d3b224004d5f5c35605586ccff08e57001  $model" | sha256sum -c -
fi
```

If a checksum fails, stop and check the revision, the input and the conversion environment before comparing anything.

```bash
if [[ "$variant" == tq1 ]]; then
  export GGML_TQ1K=1 GGML_TQ1K_RPW1=1 GGML_TQ1K_RPWN=4
fi
./build/bin/llama-server -m "$model" --host 127.0.0.1 --port 8080 \
  -ngl 99 -fa on -ctk f16 -ctv f16 -c 81920 -np 1 -b 2048 -ub 1024 \
  -t 8 --jinja --reasoning-format deepseek --no-webui --cache-ram 0 -fit off
```

For a baseline, build a separate copy with only LoyalAI's runtime patch.

## Optional drafter

For DFlash2, set `draft` to the path of your own copy of `Qwen3.8-27B-DFlash2-Q4_K_M.gguf` from [Inco AI's DFlash2 GGUF release](https://huggingface.co/incoai/Qwen3.8-27B-DFlash2-GGUF). Append `--spec-type draft-dflash2 --model-draft "$draft" -ngld 99 --spec-draft-n-max 3` to the manual server command. The drafter is a separate download. Two files have been offered under this name:

- **The file we measured with** (the speed tables above and the equality checks below): revision `51962825` of that repository (short commit id; the full id was not recorded), SHA-256 `1a25c56858e1ebe93f2718ac1d49d1151f9323325c1bbfd6209370f4db131ebd`.
- **The file offered on 18 December 2026:** revision `144eb06583b4fb0b6e54bc814b16a206a240f4d2`, 1,143,006,816 bytes, SHA-256 `d169ad335929adc0d77e10e2523f968f3e75f547637ad739b0a137ccde111b5f`. We have run it in two installation tests on one RTX 5060 Ti on 18 December 2026, once with the `tq1` build and once with the `q2` build. In both, the 32 prompts gave the same text, token strings and log probabilities as with the earlier file (32 of 32 each, see "Installation tests" below). That is all we know about it. We have no speed figure for it and make no speed claim for it.

With a drafter the generated text can differ from the text without one (see "What we verified"), so compare a run with a drafter only against a run with the same drafter. Check the SHA-256 of the drafter you use against the publisher's page and say which file you used when you report a result.

## What we verified

**Same output.** We ran 32 fixed prompts and compared a patched build with the build we had measured earlier, using the same model file. For `tq1.patch` on the RTX 5090 and `q2.patch` on the RTX 5060 Ti the patched side is a fresh build of the pinned sources with LoyalAI's patch plus that one patch from this repository. For `q2.patch` on the RTX 5090 the patched side is the measured build itself, not a rebuild from `patches/q2.patch`. Text, token strings and reported log probabilities (top three alternatives) matched on **32 of 32** prompts in every comparison, without a drafter and with the earlier DFlash2 drafter file above (`1a25c568…`, `--spec-draft-n-max 3`). Settings: greedy, 256 output tokens, thinking off, one slot, KV cache f16; context window as in the table.

| Patch | Output checked on (context window) | Compared with |
|---|---|---|
| `tq1.patch` | RTX 5090 (81,920) | The tq1 build we measured. Also 32 of 32 with the patch's default settings (`RPW1=4`, `RPWN=2`) and with `GGML_TQ1K=0`. The GPU code of the two builds is identical function by function (7,601 of 7,601). |
| `q2.patch` | RTX 5060 Ti 16 GB (81,920) | The q2 build we measured. |
| `q2.patch` | RTX 5090 (132,096) | The measured build (not a rebuild from `patches/q2.patch`) against the unpatched reference build of the speed series above, also 32 of 32. |

This shows equal output on 32 prompts with about 5,300 generated tokens in total per comparison. It does not show equal output on all inputs.

**Installation tests, 18 December 2026** (one RTX 5060 Ti 16 GB, a fresh build made by `install.sh`, same 32 prompts and settings, context window 81,920):

| Test | Compared | Text | Tokens | Log probabilities exact |
|---|---|---|---|---|
| Path B (`q2`), fresh build and fresh repack | Stored q2 reference, no drafter | 32/32 | 32/32 | 32/32 |
| Path B (`q2`), fresh build, current drafter file | Stored q2 reference with the earlier drafter file | 32/32 | 32/32 | 32/32 |
| Path B (`q2`), fresh build | No drafter against current drafter file | 25/32 | 25/32 | 0/32 |
| Path A (`tq1`), fresh build | Kernel on against `GGML_TQ1K=0`, no drafter | 32/32 | 32/32 | 32/32 |
| Path A (`tq1`), fresh build | Earlier drafter file against current drafter file, same build | 32/32 | 32/32 | 32/32 |
| Path A (`tq1`), fresh build | No drafter against current drafter file | 32/32 | 32/32 | 0/32 |

The equalities hold within one setting. A drafter changes the computation: with `q2` the text differed on 7 of 32 prompts and the log probabilities on all 32, with `tq1` the text matched and the log probabilities did not. For path A on the RTX 5060 Ti we have no earlier measured build to compare with, only kernel on against off in the same fresh build; the tq1 comparison with a measured build is the RTX 5090 one above.

**Installation test, 19 December 2026** (one RTX 5060 Ti 16 GB, Linux, CUDA 13.3; private installation check of commit [`04a43585`](https://github.com/aktor-lab/Loyal-6GB/commit/04a435852f0dc2c193cbfbf4892fb72062a1a360)):

The first attempt stopped during server linking before reaching the model step. The successful Q2 attempt used the authenticated private GitHub clone on Mac and an identical Git bundle on Linux. `install.sh --variant q2 --cuda-home … --download-model --create-venv` checked the downloaded original’s pinned size (6,163,839,520 bytes) and SHA-256 (`fd6c4ab8…`) before use, then repacked it and checked the Q2 file’s size (7,874,329,120 bytes) and SHA-256 (`5d0d3033…`). No external CUDA search path was set. The CUDA build completed, `verify.sh` and `verify.sh --smoke` passed, and the separately started server returned exactly `144` to “What is 12 times 12?”. The server stopped cleanly. This was one Q2 installation test; it provides no new TQ1 result or speed measurement.

**Lossless repack.** `repack_q2.py` changes only how the ternary tensors are stored. All 400 converted tensors matched bit for bit after decoding, all 451 other tensors matched byte for byte and 51 metadata entries matched. The Q2_0 computation uses different arithmetic than TQ1_0, so switching from the original file to the repack can change generated text. The 32-prompt checks above compare builds **within** each format, never across formats. The metadata is copied from the original, so identify the converted file by its name and checksum. The converted file we tested (SHA-256 `5d0d3033f9b829a74b25d1ee2272b0d3b224004d5f5c35605586ccff08e57001`) was made with an earlier version of `repack_q2.py` that differs from the one in this repository only by a comment line, the position of `import os` and the two-line overwrite guard. On 18 December 2026 `install.sh --variant q2` ran this version on the original file: the output has the same size and the same SHA-256, and is byte-identical to the earlier file (`cmp`).

## Verify locally (`aktor-verify`)

<img src="https://raw.githubusercontent.com/aktor-lab/aktor-verify/v0.1.7/docs/sample-card.png" alt="aktor-verify sample card" width="300" align="right">

With the server running (`./scripts/start.sh`, port 8080), verify your own machine offline in about 1–2 minutes: a sealed `receipt.json` plus a `receipt.png` card, nothing is uploaded. It needs `uv`. This is a separate check from `./scripts/verify.sh`, which checks the build and the model file before the start.

```bash
uvx --from git+https://github.com/aktor-lab/aktor-verify@v0.1.7 aktor-verify \
  --url http://127.0.0.1:8080/v1 --recipe ./aktor.json \
  --weights loyal-build.tq1/loyal-6gb.gguf --engine-version 1f1e6cb2 --yes
```

Exit codes: `0` pass · `2` sanity check failed · `3` below the recipe's expected range · `1` tool error. `aktor.json` lists the two pinned model files (original and Q2_0 repack) and the llama.cpp commit; it holds no expected or reference speed yet, so exit `3` does not occur and the card shows no comparison. The receipt is self-reported. For the repack, give `--weights` the repacked file.

## License and credits

- **Our contributions** (the two patches, `repack_q2.py`, the scripts and this documentation) are under the [MIT License](LICENSE).
- **Base:** [llama.cpp](https://github.com/ggml-org/llama.cpp/tree/1f1e6cb26a478c772d8d1c1d456f62ecd1a3be6c) at commit `1f1e6cb2`, copyright 2023–2026 The ggml authors, [MIT](licenses/llama.cpp.txt). The patches modify its CUDA code.
- **Model and runtime patch:** [Loyal 6GB](https://huggingface.co/LoyalAI/loyal-6gb/tree/0508997ee518ecf7372cddf59200c83a694ab27f) by LoyalAI, based on [Qwen3.8-27B](https://huggingface.co/Qwen/Qwen3.8-27B) by the Qwen team, [Apache 2.0](licenses/LoyalAI.txt). The runtime patch has no license header of its own; it is part of LoyalAI's repository, which is under Apache 2.0. The installer downloads LoyalAI's runtime patch and model directly from LoyalAI's Hugging Face repository at the pinned revision; neither is redistributed here.
- **Optional drafter:** [Inco AI's DFlash2 GGUF release](https://huggingface.co/incoai/Qwen3.8-27B-DFlash2-GGUF) is a separate download, not included here. Its model card states Apache 2.0 (read on 19 December 2026; the repository has no separate license file) and asks that the DFlash paper (Chen, Liang and Liu, ICML 2026) be cited together with the DFlash 2 blog post.
- Provenance and the list of our changes: [`NOTICES.md`](NOTICES.md).

## For coding agents and automation

- [`AGENTS.md`](AGENTS.md): checklist with exact steps, verification and stop conditions.
- [`scripts/pins.sh`](scripts/pins.sh): every pinned commit, URL and SHA-256 in one file.
- [`aktor.json`](aktor.json): manifest for `aktor-verify` (pinned model hashes and engine commit, no speed figures).
- [`SHA256SUMS`](SHA256SUMS): checksums of every file in this repository. `install.sh` and `verify.sh` check them first.
- `tests/offline-check.sh`: checks the scripts with placeholder files, without a GPU, a build or a download.
