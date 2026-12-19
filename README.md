<p align="center">
  <img src="assets/preview-banner.png" width="100%" alt="Loyal 6GB on CUDA — llama.cpp kernels for the RTX 5060 Ti 16 GB and RTX 5090">
</p>

<p align="center">
  <strong><a href="https://aktorlab.com">Aktor Lab</a></strong> · <a href="https://github.com/Nipale-ai">Niklas Lenz (Nipale-ai)</a> · <a href="https://github.com/Maxrio9">Lasse (Maxrio9)</a>
</p>

# Loyal 6GB on CUDA

[Quick start](#quick-start) · [Install with a coding agent](#option-2-install-with-your-coding-agent-copy-paste-prompt) · [Benchmarks](#measured-speed) · [Verification](#what-we-verified)

Two small CUDA patches for [llama.cpp](https://github.com/ggml-org/llama.cpp) that change how the matrix-vector kernels read the weights of [LoyalAI's Loyal 6GB](https://huggingface.co/LoyalAI/loyal-6gb/tree/0508997ee518ecf7372cddf59200c83a694ab27f), plus a converter, an installer and checks. Both paths start with the same pinned build of llama.cpp and LoyalAI's own runtime patch.

This is not an official LoyalAI or llama.cpp release. It contains patches, a converter and scripts. **It contains no model weights and no drafter weights.**

> [!WARNING]
> **Status.**
> - The two patches are checked: a build from `tq1.patch` (RTX 5090) and a build from `q2.patch` (RTX 5060 Ti 16 GB) gave the same output on 32 of 32 prompts as the builds we had measured. On the RTX 5090 the `q2.patch` check compared the measured build itself, not a rebuild from `q2.patch`.
> - The two installation samples from 18 December 2026 remain documented below. On 19 December 2026, the Q2 installation path was also tested on one RTX 5060 Ti 16 GB: the pinned model was downloaded and checked before repacking, the repacked file was checked, and build, verify, smoke and a live chat response passed. The private test used the authenticated GitHub clone on Mac and its identical Git bundle on Linux. See “Installation test, 19 December 2026” below; this does not add a TQ1 test or a speed measurement.
> - The installer finds `nvcc` itself or accepts `--cuda-home DIR`; for that toolkit it passes existing runtime library directories to child processes without changing global settings or requiring externally set `PATH` or `LD_LIBRARY_PATH`. The successful 19 December Q2 test used this path.
> - `repack_q2.py` in this form ran in the path B test and produced a file of 7,874,329,120 bytes with SHA-256 `5d0d3033...`, the same file we had tested before.
> - Equal output is claimed **per setting**: no drafter against a measured build without a drafter, or a named drafter against a measured build with that drafter. Switching the drafter on or off changes the output (see "What we verified").
> - The drafter file offered today under the same name is a **different file** from the one we measured with (see "Optional drafter" below). All drafter speed figures here come from the earlier file; we make no speed claim for the file offered today.

> [!IMPORTANT]
> **Tested hardware only:** NVIDIA Blackwell, compute capability `12.0` (`sm_120`): RTX 5060 Ti 16 GB and RTX 5090, Linux, CUDA 13.3, GCC 14.2.
> **Not tested:** any other GPU or architecture, both patches in one build, DGX Spark, Mac, Windows, any CUDA other than 13.3.
> The `q2` patch has no runtime switch and is active on every CUDA architecture it is built for, so on an untested GPU it can change behaviour. `install.sh` stops if no GPU with compute capability `12.0` is present; with several GPUs, at least one of them `12.0`, it only warns and builds for `12.0`. `start.sh` and `verify.sh` do not check the GPU: choose a tested GPU yourself (for example with `CUDA_VISIBLE_DEVICES`).

---

## Quick Start

### Option 1: Install with the scripts

```bash
git clone https://github.com/aktor-lab/Loyal-6GB.git && cd Loyal-6GB
./scripts/install.sh --variant tq1 --download-model   # checks hashes, builds the pinned engine with LoyalAI's runtime patch plus the tq1 patch, downloads and verifies the model
```

Without `--work-dir` the work directory is `./work/tq1-<date and time>` in this repository (`./work` is created if it is missing and is ignored by git). When it finishes, `install.sh` prints the exact `verify.sh` and `start.sh` commands for your work directory and model file. Run the `verify.sh` command as printed, then the same command with `--smoke` added (it starts and stops its own server on port 8089, so run it before `start.sh` or stop your server first), then the `start.sh` command. It needs Linux, git, curl, CMake, a C++ compiler, CUDA with `nvcc` (if `nvcc` is not on `PATH`, `install.sh` looks in `$CUDA_HOME`, `$CUDA_PATH`, `/usr/local/cuda`, `/opt/cuda` and `/usr/local/cuda-<version>`, or you pass `--cuda-home DIR`, the folder that contains `bin/nvcc`; it then records that folder (as an absolute path) in `BUILD-INFO.txt`, and `start.sh` (and `verify.sh --smoke`, which starts the server through `start.sh`) puts its library folder in front of `LD_LIBRARY_PATH` for the server process only, so you set nothing yourself (this lookup has so far been checked offline only, see "Status" above); if `nvcc` is on `PATH` but the CUDA libraries are not on the system library path, the server fails with `libcudart.so.13: cannot open shared object file` and you set `LD_LIBRARY_PATH` yourself), an NVIDIA GPU with compute capability `12.0` and free disk (20 GiB for path A, 30 GiB for path B). Add `--model-file /path/to/loyal-6gb.gguf` instead of `--download-model` to reuse a `loyal-6gb.gguf` you already have (read only, hash checked).

Path B (repacked Q2_0 file) needs Python 3.10+ and the converter's packages (`numpy`, `tqdm`, `pyyaml`, `requests`):

```bash
./scripts/install.sh --variant q2 --download-model --create-venv   # --create-venv installs the checkout's gguf-py and its declared dependencies from PyPI (unpinned) into the work directory
```

The installer needs internet access. It clones llama.cpp from GitHub at the pinned commit and downloads LoyalAI's runtime patch from Hugging Face (with `--download-model` also the 6.16 GB model). It never uses sudo, never changes a system setting, never overwrites or deletes an existing path (a new work directory is created for every run) and downloads only from the sources pinned in [`scripts/pins.sh`](scripts/pins.sh): LoyalAI's patch and the model are checked against their SHA-256 before use, llama.cpp against the pinned commit id (`git rev-parse HEAD`). `--dry-run` shows the plan and checks this repository's files without touching anything. The one unpinned fetch is `--create-venv`: it runs `pip install` on the checkout's `gguf-py`, so pip also fetches that package's declared dependencies from PyPI without a pin.

### Option 2: Install with Your Coding Agent (Copy-Paste Prompt)

Paste this into **Claude Code, Codex, Cursor, Antigravity, or OpenCode**:

```text
Set up Loyal 6GB with the Aktor Lab CUDA patches using https://github.com/aktor-lab/Loyal-6GB.
Follow AGENTS.md and scripts/pins.sh strictly: first check the GPU (this release is tested only on NVIDIA compute
capability 12.0, for example RTX 5060 Ti and RTX 5090), CUDA and free disk (20 GiB for path A, 30 GiB for path B),
and stop and report if the GPU is not supported (if nvcc is not on PATH, find the CUDA folder that contains bin/nvcc and pass it as --cuda-home; change no system setting). Use path A (--variant tq1) with the original loyal-6gb.gguf unless
I ask for the repacked Q2_0 path (--variant q2). Never use sudo, never change drivers, CUDA or system settings,
never overwrite an existing file, and stop on any hash mismatch. Run ./scripts/install.sh (reusing a local
loyal-6gb.gguf with --model-file if I have one), then ./scripts/verify.sh, then ./scripts/verify.sh --smoke (it starts
its own server, so no other server may be running on that GPU), and only then start the server with ./scripts/start.sh.
Report the GPU, the llama.cpp commit, the model file's SHA-256 and the verification output.
```

*(Manual commands without the scripts are below. Exact steps and stop conditions for agents are in [`AGENTS.md`](AGENTS.md).)*

---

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

**Optional drafter (DFlash2).** Append `--spec-type draft-dflash2 --model-draft "$draft" -ngld 99 --spec-draft-n-max 3` to the server command and set `draft` to your own copy of `Qwen3.8-27B-DFlash2-Q4_K_M.gguf` from [Inco AI's DFlash2 GGUF release](https://huggingface.co/incoai/Qwen3.8-27B-DFlash2-GGUF). It is not included. Two files have been offered under this name:

- **The file we measured with** (the speed tables and the equality runs below): revision `51962825` of that repository (short commit id; the full id was not recorded), SHA-256 `1a25c56858e1ebe93f2718ac1d49d1151f9323325c1bbfd6209370f4db131ebd`.
- **The file offered on 18 December 2026:** revision `144eb06583b4fb0b6e54bc814b16a206a240f4d2`, 1,143,006,816 bytes, SHA-256 `d169ad335929adc0d77e10e2523f968f3e75f547637ad739b0a137ccde111b5f`. We have run it in two installation tests on one RTX 5060 Ti on 18 December 2026, once with the `tq1` build and once with the `q2` build. In both, the 32 prompts gave the same text, token strings and log probabilities as with the earlier file (32 of 32 each, see "Installation tests" below). That is all we know about it. We have no speed figure for it and make no speed claim for it.

With a drafter the generated text can differ from the text without one (see "What we verified"), so compare a run with a drafter only against a run with the same drafter. Check the SHA-256 of the drafter you use against the publisher's page and say which file you used when you report a result.

---

## What we verified

**Same output.** We ran 32 fixed prompts and compared a patched build with the build we had measured earlier, using the same model file. For `tq1.patch` on the RTX 5090 and `q2.patch` on the RTX 5060 Ti the patched side is a fresh build of the pinned sources with LoyalAI's patch plus that one patch from this repository. For `q2.patch` on the RTX 5090 the patched side is the measured build itself, not a rebuild from `patches/q2.patch`. Text, token strings and reported log probabilities (top three alternatives) matched on **32 of 32** prompts in every comparison, without a drafter and with the earlier DFlash2 drafter file above (`1a25c568…`, `--spec-draft-n-max 3`). Settings: greedy, 256 output tokens, thinking off, one slot, KV cache f16; context window as in the table.

| Patch | Output checked on (context window) | Compared with |
|---|---|---|
| `tq1.patch` | RTX 5090 (81,920) | The tq1 build we measured. Also 32 of 32 with the patch's default settings (`RPW1=4`, `RPWN=2`) and with `GGML_TQ1K=0`. The GPU code of the two builds is identical function by function (7,601 of 7,601). |
| `q2.patch` | RTX 5060 Ti 16 GB (81,920) | The q2 build we measured. |
| `q2.patch` | RTX 5090 (132,096) | The measured build (not a rebuild from `patches/q2.patch`) against the unpatched reference build of the speed series below, also 32 of 32. |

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

## Measured speed

Decode speed in tokens per second for one request at a time. Every column or row with a drafter was measured with the earlier drafter file (`1a25c568…`, see "Optional drafter"); we make no speed claim for the file offered today. Short prompt, 512 output tokens, thinking off, seed 42, sampling settings from LoyalAI's model card (not greedy), KV cache f16, one slot, same flags and same file on both sides of every comparison, builds from the same llama.cpp commit. Each cell is the mean of two passes unless marked. These are our measurements on our machines; yours will differ with GPU, clocks, context and drafter settings.

**Path A, `tq1.patch`, original TQ1_0 file, measured with `RPW1=1` `RPWN=4`.** Both columns with a drafter use the same DFlash2 drafter (3 draft tokens). We did not measure the patch without a drafter in a matched series.

| GPU | Context | LoyalAI alone | LoyalAI + drafter | Patched + drafter | Change with drafter |
|---|---:|---:|---:|---:|---:|
| RTX 5060 Ti 16 GB | 98,304 | 30.9 | 24.4 | **43.0** | +77% |
| RTX 5090 | 132,096 | 86.3 | 72.8 | **112.5** | +54% |

The percentage compares the two runs with the same drafter. All speeds are in tokens per second.

The patch was rebuilt from clean sources after these measurements and matched the measured build, see above.

**Path B, `q2.patch`, repacked Q2_0 file.**

| GPU | Context | Drafter | Unpatched Q2_0 | Patched Q2_0 | Change |
|---|---:|:---:|---:|---:|---:|
| RTX 5060 Ti 16 GB | 81,920 | Off | 43.00 | **45.23** | +5.2% |
| RTX 5060 Ti 16 GB | 81,920 | On | 61.24 | **69.58** | +13.6% |
| RTX 5090 | 132,096 | Off | 120.25 | **123.65** | +2.8% |
| RTX 5090 | 132,096 | On | 163.84 | **168.96** | +3.1% (inconclusive) |

Speeds are in tokens per second. We ran each setup once on the RTX 5060 Ti and twice in A-B-B-A order on the RTX 5090. **The 3.1% difference on the RTX 5090 with the drafter is not a proven gain.**

On both cards the unpatched baseline figures (43.00 and 61.24 on the RTX 5060 Ti, 120.25 and 163.84 on the RTX 5090) come from a build of the same llama.cpp commit that also carried our TQ1_0 addition (unused for a Q2_0 file). On the RTX 5060 Ti both sides are single runs, not interleaved. The two drafter figures are single runs; repeat runs of the unpatched side with the drafter gave 61.19 and 63.38, so read the gain as roughly 10 to 14%. On the RTX 5090 the runs with a drafter vary by up to 7% within one side, and the 95% interval of the difference includes zero. The RTX 5090 in this series ran at its 450 W power limit; we changed no clock or power setting for any of these runs. Prefill speed did not change measurably in the 5090 q2 series (+0.04% at a 32K prompt, no drafter).

Numbers are decode speed only. We make no claim about quality beyond the equality checks above.

---

## License and credits

- **Our contributions** (the two patches, `repack_q2.py`, the scripts and this documentation) are under the [MIT License](LICENSE).
- **Base:** [llama.cpp](https://github.com/ggml-org/llama.cpp/tree/1f1e6cb26a478c772d8d1c1d456f62ecd1a3be6c) at commit `1f1e6cb2`, copyright 2023–2026 The ggml authors, [MIT](licenses/llama.cpp.txt). The patches modify its CUDA code.
- **Model and runtime patch:** [Loyal 6GB](https://huggingface.co/LoyalAI/loyal-6gb/tree/0508997ee518ecf7372cddf59200c83a694ab27f) by LoyalAI, based on [Qwen3.8-27B](https://huggingface.co/Qwen/Qwen3.8-27B) by the Qwen team, [Apache 2.0](licenses/LoyalAI.txt). The runtime patch has no license header of its own; it is part of LoyalAI's repository, which is under Apache 2.0. The installer downloads LoyalAI's runtime patch and model directly from LoyalAI's Hugging Face repository at the pinned revision; neither is redistributed here.
- **Optional drafter:** [Inco AI's DFlash2 GGUF release](https://huggingface.co/incoai/Qwen3.8-27B-DFlash2-GGUF) is a separate download, not included here. Its model card states Apache 2.0 (read on 19 December 2026; the repository has no separate license file) and asks that the DFlash paper (Chen, Liang and Liu, ICML 2026) be cited together with the DFlash 2 blog post.
- Provenance and the list of our changes: [`NOTICES.md`](NOTICES.md).

## For coding agents and automation

- [`AGENTS.md`](AGENTS.md): checklist with exact steps, verification and stop conditions.
- [`scripts/pins.sh`](scripts/pins.sh): every pinned commit, URL and SHA-256 in one file.
- [`SHA256SUMS`](SHA256SUMS): checksums of every file in this repository. `install.sh` and `verify.sh` check them first.
- `tests/offline-check.sh`: checks the scripts with placeholder files, without a GPU, a build or a download.
