# Loyal 6GB on CUDA

**Aktor Lab** · [Niklas Lenz](https://github.com/Nipale-ai)

Two small CUDA patches for [llama.cpp](https://github.com/ggml-org/llama.cpp) that change how the matrix-vector kernels read the weights of [LoyalAI's Loyal 6GB](https://huggingface.co/LoyalAI/loyal-6gb/tree/0508997ee518ecf7372cddf59200c83a694ab27f), plus a converter, an installer and checks. Both paths start with the same pinned build of llama.cpp and LoyalAI's own runtime patch.

This is not an official LoyalAI or llama.cpp release. It contains patches, a converter and scripts. **It contains no model weights and no drafter weights.**

> [!WARNING]
> **Status.** The two patches are checked: with each patch the output was the same on 32 of 32 prompts as with the builds we had measured, on the cards named below (RTX 5060 Ti 16 GB and RTX 5090).
> The complete installation path (`install.sh`, `verify.sh` and `start.sh` on a real GPU) has **not** been run end to end yet.
> The drafter file offered today under the same name is **not** the file we tested (see "Optional drafter" below).

| Path | Your model file | Patch | What it changes |
|---|---|---|---|
| **A** | LoyalAI's original `loyal-6gb.gguf` (TQ1_0, 6,163,839,520 bytes) | `patches/tq1.patch` (`--variant tq1`) | CUDA matrix-vector kernel for decoding |
| **B** | The same model repacked by you with `repack_q2.py` into Q2_0 (7,874,329,120 bytes) | `patches/q2.patch` (`--variant q2`) | Row grouping and prefetch for the Q2_0 kernel |

**Use one patch per build.** The repacked file is not distributed here: you make it yourself from LoyalAI's original, and the installer checks the result by size and SHA-256.

> [!IMPORTANT]
> **Tested hardware only:** NVIDIA Blackwell, compute capability `12.0` (`sm_120`): RTX 5060 Ti 16 GB and RTX 5090, Linux, CUDA 13.3, GCC 14.2.
> **Not tested:** any other GPU or architecture, both patches in one build, DGX Spark, Mac, Windows, any CUDA other than 13.3.
> The `q2` patch has no runtime switch and is active on every CUDA architecture it is built for, so on an untested GPU it can change behaviour. The installer stops on a GPU that is not compute capability `12.0`.

---

## Quick Start

### Option 1: Install with the scripts

```bash
git clone https://github.com/aktor-lab/Loyal-6GB.git && cd Loyal-6GB
./scripts/install.sh --variant tq1 --download-model   # checks hashes, builds the pinned engine with LoyalAI's runtime patch plus the tq1 patch, downloads and verifies the model
```

When it finishes, `install.sh` prints the exact `verify.sh` and `start.sh` commands for your work directory and model file. Run those two commands as printed. It needs Linux, git, curl, CMake, a C++ compiler, CUDA with `nvcc`, an NVIDIA GPU with compute capability `12.0` and free disk (20 GiB for path A, 30 GiB for path B). Add `--model-file /path/to/loyal-6gb.gguf` instead of `--download-model` to reuse a `loyal-6gb.gguf` you already have (read only, hash checked).

Path B (repacked Q2_0 file) needs Python 3.10+ with `numpy`, `tqdm`, `pyyaml` and `requests` for the converter:

```bash
./scripts/install.sh --variant q2 --download-model --create-venv   # --create-venv installs those four packages from PyPI into the work directory
```

It never uses sudo, never changes a system setting, never overwrites or deletes an existing path (a new work directory is created for every run) and downloads only from the sources pinned in [`scripts/pins.sh`](scripts/pins.sh), each checked against its SHA-256 before use. `--dry-run` shows the plan and checks this repository's files without touching anything. The one unpinned fetch is `--create-venv` (Python packages from PyPI).

### Option 2: Install with Your Coding Agent (Copy-Paste Prompt)

Paste this into **Claude Code, Codex, Cursor, Antigravity, or OpenCode**:

```text
Set up Loyal 6GB with the Aktor Lab CUDA patches using https://github.com/aktor-lab/Loyal-6GB.
Follow AGENTS.md and scripts/pins.sh strictly: first check the GPU (this release is tested only on NVIDIA compute
capability 12.0, for example RTX 5060 Ti and RTX 5090), CUDA and free disk (20 GiB for path A, 30 GiB for path B),
and stop and report if the GPU is not supported. Use path A (--variant tq1) with the original loyal-6gb.gguf unless
I ask for the repacked Q2_0 path (--variant q2). Never use sudo, never change drivers, CUDA or system settings,
never overwrite an existing file, and stop on any hash mismatch. Run ./scripts/install.sh (reusing a local
loyal-6gb.gguf with --model-file if I have one), then ./scripts/verify.sh, start the server with ./scripts/start.sh,
run ./scripts/verify.sh --smoke, and report the GPU, the llama.cpp commit, the model file's SHA-256 and the verification output.
```

*(Manual commands without the scripts are below. Exact steps and stop conditions for agents are in [`AGENTS.md`](AGENTS.md).)*

---

## Settings that matter

**Path A (TQ1_0): start the server with `GGML_TQ1K_RPW1=1` and `GGML_TQ1K_RPWN=4`.** These are the values we measured with. Without them the patch uses `RPW1=4` and `RPWN=2`: the output stays the same, but those defaults are not what we measured. `scripts/start.sh` sets both. `GGML_TQ1K=0` switches the patch's kernel off and returns to LoyalAI's kernel.

**Path B (Q2_0):** nothing to set. The patch has no runtime switch.

The rest of the command line is the one we measured with: `-ngl 99 -fa on -ctk f16 -ctv f16 -c 81920 -np 1 -b 2048 -ub 1024 -t 8 --jinja --reasoning-format deepseek --no-webui --cache-ram 0 -fit off`. The server listens on `127.0.0.1` only.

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
git clone --filter=blob:none --no-checkout https://github.com/ggml-org/llama.cpp.git src
git -C src checkout --detach "$rev"
curl -fL "$origin/runtime/llama-cpp-explicit-post.patch" -o loyal.patch
echo "ca5c760cb0879a83279f9d0675892b1b8b9e0f7b62a736bb960a87f8784c39b6  loyal.patch" | sha256sum -c -
git -C src apply --check "$work/loyal.patch" && git -C src apply "$work/loyal.patch"      # LoyalAI's patch first
git -C src apply --check "$repo/patches/$variant.patch" && git -C src apply "$repo/patches/$variant.patch"
cmake -S src -B build -DCMAKE_BUILD_TYPE=Release -DGGML_CUDA=ON \
  -DCMAKE_CUDA_ARCHITECTURES=120 -DGGML_NATIVE=OFF \
  -DLLAMA_CURL=OFF -DLLAMA_USE_PREBUILT_UI=OFF
cmake --build build --parallel 4 --target llama-server
```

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

**Optional drafter (DFlash2).** Append `--spec-type draft-dflash2 --model-draft "$draft" -ngld 99 --spec-draft-n-max 3` to the server command and set `draft` to your own copy of `Qwen3.8-27B-DFlash2-Q4_K_M.gguf` from [Inco AI's DFlash2 GGUF release](https://huggingface.co/incoai/Qwen3.8-27B-DFlash2-GGUF). It is not included. The file we tested was at revision `51962825` of that repository (short commit id; the full id was not recorded) and had SHA-256 `1a25c56858e1ebe93f2718ac1d49d1151f9323325c1bbfd6209370f4db131ebd`. On 18 December 2026 the file with that name on the publisher's page had a different hash (`d169ad335929adc0d77e10e2523f968f3e75f547637ad739b0a137ccde111b5f`); we have not tested that one.

---

## What we verified

**Same output.** For each patch we built the pinned sources with LoyalAI's patch plus that one patch, ran 32 fixed prompts and compared with the build we had measured earlier, using the same model file. Text, token strings and reported log probabilities (top three alternatives) matched on **32 of 32** prompts in every comparison, without a drafter and with the DFlash2 drafter above (`--spec-draft-n-max 3`). Settings: greedy, 256 output tokens, thinking off, one slot, KV cache f16; context window as in the table.

| Patch | Output checked on (context window) | Compared with |
|---|---|---|
| `tq1.patch` | RTX 5090 (81,920) | The tq1 build we measured. Also 32 of 32 with the patch's default settings (`RPW1=4`, `RPWN=2`) and with `GGML_TQ1K=0`. The GPU code of the two builds is identical function by function (7,601 of 7,601). |
| `q2.patch` | RTX 5060 Ti 16 GB (81,920) | The q2 build we measured. |
| `q2.patch` | RTX 5090 (132,096) | An unpatched Q2_0 build, also 32 of 32. |

This shows equal output on 32 prompts with about 5,300 generated tokens in total per comparison. It does not show equal output on all inputs.

**Lossless repack.** `repack_q2.py` changes only how the ternary tensors are stored. All 400 converted tensors matched bit for bit after decoding, all 451 other tensors matched byte for byte and 51 metadata entries matched. The Q2_0 computation uses different arithmetic than TQ1_0, so switching from the original file to the repack can change generated text. The 32-prompt checks above compare builds **within** each format, never across formats. The metadata is copied from the original, so identify the converted file by its name and checksum.

## Measured speed

Decode speed in tokens per second for one request at a time. Short prompt, 512 output tokens, thinking off, seed 42, sampling settings from LoyalAI's model card (not greedy), KV cache f16, one slot, same flags and same file on both sides of every comparison, builds from the same llama.cpp commit. Each cell is the mean of two passes unless marked. These are our measurements on our machines; yours will differ with GPU, clocks, context and drafter settings.

**Path A, `tq1.patch`, original TQ1_0 file, measured with `RPW1=1` `RPWN=4`.** Both columns with a drafter use the same DFlash2 drafter (3 draft tokens). We did not measure the patch without a drafter in a matched series.

| GPU (context window) | LoyalAI kernel, no drafter | LoyalAI kernel + drafter | `tq1.patch` kernel + drafter |
|---|---:|---:|---:|
| RTX 5060 Ti 16 GB (98,304) | 30.9 | 24.4 | **43.0** (+77% vs. same drafter) |
| RTX 5090 (132,096) | 86.3 | 72.8 | **112.5** (+54% vs. same drafter) |

The patch was rebuilt from clean sources after these measurements and matched the measured build, see above.

**Path B, `q2.patch`, repacked Q2_0 file.**

| GPU (context window) | Setup | Unpatched Q2_0 kernel | With `q2.patch` |
|---|---|---:|---:|
| RTX 5060 Ti 16 GB (81,920) | no drafter, one run each | 43.00 | 45.23 (+5.2%) |
| RTX 5060 Ti 16 GB (81,920) | drafter, one run each | 61.24 | 69.58 (+13.6%) |
| RTX 5090 (132,096) | no drafter, two passes in A-B-B-A order | 120.25 | 123.65 (+2.8%) |
| RTX 5090 (132,096) | drafter, two passes in A-B-B-A order | 163.84 | 168.96 (+3.1%, **not a proven gain**) |

On the RTX 5060 Ti the two drafter figures are single runs; repeat runs of the unpatched side with the drafter gave 61.19 and 63.38, so read the gain as roughly 10 to 14%. On the RTX 5090 the runs with a drafter vary by up to 7% within one side, and the 95% interval of the difference includes zero. The RTX 5090 in this series ran at its 450 W power limit; we changed no clock or power setting for any of these runs. Prefill speed did not change measurably in the 5090 q2 series (+0.04% at a 32K prompt, no drafter).

Numbers are decode speed only. We make no claim about quality beyond the equality checks above.

---

## License and credits

- **Our contributions** (the two patches, `repack_q2.py`, the scripts and this documentation) are under the [MIT License](LICENSE).
- **Base:** [llama.cpp](https://github.com/ggml-org/llama.cpp/tree/1f1e6cb26a478c772d8d1c1d456f62ecd1a3be6c) at commit `1f1e6cb2`, copyright 2023–2026 The ggml authors, [MIT](licenses/llama.cpp.txt). The patches modify its CUDA code.
- **Model and runtime patch:** [Loyal 6GB](https://huggingface.co/LoyalAI/loyal-6gb/tree/0508997ee518ecf7372cddf59200c83a694ab27f) by LoyalAI, based on [Qwen3.8-27B](https://huggingface.co/Qwen/Qwen3.8-27B) by the Qwen team, [Apache 2.0](licenses/LoyalAI.txt). The installer downloads LoyalAI's runtime patch and model directly from LoyalAI's Hugging Face repository at the pinned revision; neither is redistributed here.
- Provenance and the list of our changes: [`NOTICES.md`](NOTICES.md).

## For coding agents and automation

- [`AGENTS.md`](AGENTS.md): checklist with exact steps, verification and stop conditions.
- [`scripts/pins.sh`](scripts/pins.sh): every pinned commit, URL and SHA-256 in one file.
- [`SHA256SUMS`](SHA256SUMS): checksums of every file in this repository. `install.sh` and `verify.sh` check them first.
- `tests/offline-check.sh`: checks the scripts with placeholder files, without a GPU, a build or a download.
