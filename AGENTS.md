# Loyal-6GB — Instructions for Coding Agents

These steps are for an agent (or a person) who wants to build, run and check Loyal 6GB with the Aktor Lab CUDA patches
from this repository on their own NVIDIA GPU. `README.md` has the background and the measured numbers; this file is the
checklist. The Aktor Lab contributors to this project are **Niklas Lenz (`Nipale-ai`)** and **Lasse (`Maxrio9`)**. Loyal 6GB is
LoyalAI's model and llama.cpp is the base; this is not an official release of either.

> **Status.**
> - The two patches are checked: a build from `tq1.patch` (RTX 5090) and a build from `q2.patch` (RTX 5060 Ti 16 GB) gave the same output on 32 of 32 prompts as the builds we had measured. On the RTX 5090 the `q2.patch` check compared the measured build itself, not a rebuild from `q2.patch`.
> - The two installation samples from 18 December 2026 remain documented below. On 19 December 2026, the Q2 installation path also passed on one RTX 5060 Ti 16 GB: the pinned original model was downloaded and checked before repacking, and the repacked file was checked; build, verify, smoke and a live chat response passed. The private test used an authenticated GitHub clone on Mac and its identical Git bundle on Linux. See the README’s “Installation test, 19 December 2026”. This adds no TQ1 test or speed measurement.
> - `install.sh` finds `nvcc` itself or accepts `--cuda-home DIR`; it passes existing runtime library directories from that toolkit to child processes without requiring external `PATH` or `LD_LIBRARY_PATH` settings. This path passed the Q2 installation test on 19 December 2026.
> - `repack_q2.py` in this form ran in the path B test and produced the pinned file (7,874,329,120 bytes, SHA-256 `5d0d3033...`).
> - Equal output is claimed per setting (no drafter against a build without a drafter, a named drafter against a build with that drafter). A drafter on or off changes the output: with `q2` the text matched on 25 of 32 prompts and the log probabilities on 0 of 32.
> - The drafter file offered today under the same name is a **different file** from the one we measured with (see `README.md`, "Optional drafter"). All drafter speed figures come from the earlier file; make no speed claim for the current one.

## Rules that always apply

- Never use `sudo`. Never change drivers, CUDA, the system, GPU clocks or power limits. Never delete anything.
- Never overwrite an existing file or directory. Every run uses a new work directory and a new output file.
- Fetch only from the sources pinned below. Check each hash before you use the file. A mismatch means **stop and report**; do not retry with a different source and do not "fix" the hash.
- Use one patch per build. Do not combine `q2` and `tq1`.
- Do not run anything on a machine or GPU the user did not give you for this.

## 1. Check the machine first

- GPU: `nvidia-smi --query-gpu=name,memory.total,compute_cap --format=csv`. This release is tested **only on compute capability `12.0`** (RTX 5060 Ti 16 GB, RTX 5090). **Stop and report if there is no such GPU.** Do not pass `--allow-untested-gpu` unless the user explicitly asks for an untested build.
- OS and tools: Linux, `git`, `curl`, `cmake`, a C++ compiler, `nvcc` (tested: CUDA 13.3, GCC 14.2). If `nvcc` is not on `PATH`, `install.sh` looks in the usual CUDA folders (`$CUDA_HOME`, `$CUDA_PATH`, `/usr/local/cuda`, `/opt/cuda`, `/usr/local/cuda-<version>`) or takes `--cuda-home DIR` (the folder that contains `bin/nvcc`); if it finds none it stops and names the fix. Do not change the system `PATH` or any system setting for this.
- Network: `install.sh` needs internet. It clones llama.cpp from GitHub (checked against the pinned commit) and downloads LoyalAI's runtime patch from Hugging Face (checked against its SHA-256); `--download-model` also downloads the 6.16 GB model; `--create-venv` runs `pip install` from PyPI without pins.
- Disk: 20 GiB free for path A, 30 GiB for path B. Stop and ask the user if there is less.
- Path B also needs Python 3.10+ with `numpy`, `tqdm`, `pyyaml` and `requests`, and enough host RAM for the converted tensors.
- Pick the path: **A** = LoyalAI's original `loyal-6gb.gguf` with `--variant tq1` (default). **B** = repack to Q2_0 yourself with `--variant q2`. Use A unless the user asks for B.
- Reuse the user's existing `loyal-6gb.gguf` with `--model-file` if there is one. Never copy or modify it.

## 2. Pinned sources (single source of truth: `scripts/pins.sh`)

| Item | Value |
|---|---|
| llama.cpp | `https://github.com/ggml-org/llama.cpp.git` at commit `1f1e6cb26a478c772d8d1c1d456f62ecd1a3be6c`; `git rev-parse HEAD` must print exactly this |
| LoyalAI runtime patch | `https://huggingface.co/LoyalAI/loyal-6gb/resolve/0508997ee518ecf7372cddf59200c83a694ab27f/runtime/llama-cpp-explicit-post.patch`, 16,336 bytes, SHA-256 `ca5c760cb0879a83279f9d0675892b1b8b9e0f7b62a736bb960a87f8784c39b6` |
| Original model | `.../resolve/0508997ee518ecf7372cddf59200c83a694ab27f/loyal-6gb.gguf`, 6,163,839,520 bytes, SHA-256 `fd6c4ab8bad7bd626b70c14fe139818b2501c54ced96130672afc01aed8ec079` |
| `patches/tq1.patch` | SHA-256 `867e10d450090511a67775688abee1b920aa481675356c26c53186b3d631ac4b` |
| `patches/q2.patch` | SHA-256 `c179ac79722db3126133635d13108e18aadb38c96d7220786d74f8079bdcab8b` |
| `repack_q2.py` | SHA-256 `e8d1a2d3124cca536157e7de6058dd6fe43c461ec4fc9913510f52995fe85fd3` |
| Repacked file (path B output) | `loyal-6gb-q2_0-repack.gguf`, 7,874,329,120 bytes, SHA-256 `5d0d3033f9b829a74b25d1ee2272b0d3b224004d5f5c35605586ccff08e57001` |
| File added by `tq1.patch` | `ggml/src/ggml-cuda/tq1k.cuh`, SHA-256 `3ea231d2995a34a48ffa843b1ae301a452b1da33033ceba81855d202f6db6e61` |
| File added by `q2.patch` | `ggml/src/ggml-cuda/q2cfg.h`, SHA-256 `404ba872b17a6a0946fbeed17ee5936909a95535ed861f600615459768b511e3` |

## 3. Install

Order is fixed: LoyalAI's patch is applied first, then exactly one patch from this repository. Build flags:
`-DCMAKE_BUILD_TYPE=Release -DGGML_CUDA=ON -DCMAKE_CUDA_ARCHITECTURES=120 -DGGML_NATIVE=OFF -DLLAMA_CURL=OFF -DLLAMA_USE_PREBUILT_UI=OFF`, target `llama-server`. Keep `120`: for this llama.cpp commit CMake turns it into `120a` itself (log line `Replacing 120 in CMAKE_CUDA_ARCHITECTURES with 120a`), so the build is for `120a`.

```sh
./scripts/install.sh --dry-run --variant tq1                       # checks this repository's files, prints the plan, changes nothing
./scripts/install.sh --variant tq1 --download-model                # or: --model-file /path/to/loyal-6gb.gguf
./scripts/install.sh --variant q2  --download-model --create-venv  # path B; --create-venv pip-installs the checkout's gguf-py and its declared dependencies from PyPI (unpinned)
```

`install.sh` does all of this itself: checks `SHA256SUMS` and the pinned hashes, clones and checks out the pinned commit and verifies it,
downloads and hash-checks LoyalAI's patch, runs `git apply --check` before every `git apply`, checks the file the patch adds, builds,
and (only with `--model-file` or `--download-model`) checks the model and, for path B, runs the converter into a new file and checks its size and hash.
Without `--work-dir` it uses `./work/<variant>-<date and time>` in this repository and creates `./work` if it is missing (git ignores it); an explicit `--work-dir` needs an existing parent directory. It refuses to start if the work directory already exists. If you must do the steps by hand, follow `README.md` ("Manual build and run") and keep every check.

## 4. Verify

```sh
./scripts/verify.sh --variant tq1 --work-dir <work dir> --model <model file>
```

It checks, and each must pass:

1. `SHA256SUMS` of this repository and the pinned hashes of the patches and the converter.
2. The work directory: llama.cpp at the pinned commit, the added file (`tq1k.cuh` or `q2cfg.h`) has the pinned hash, the other variant's file is absent, the patched source lines are present.
3. The model: size and SHA-256 (path A: the original; path B: the repacked file, `7,874,329,120` bytes).

Kernel check:

- **tq1:** the build contains the runtime switch `GGML_TQ1K_RPW1` (and, with `cuobjdump` installed, `tq1k_mmv` kernels). These are informational; the decisive check is `--smoke` below, which also runs with `GGML_TQ1K=0` and must give the same text.
- **q2:** the patch compiles in a fixed configuration and leaves no marker in the binary. The source check plus a finished build is the evidence. Optional, if Nsight Systems is installed: profile a short request and look at the grid of the Q2_0 matrix-vector kernel (with the patch, 4 rows per block for 2 to 8 columns).

Behaviour check (needs the GPU, starts its own server on `127.0.0.1:8089`, stops it afterwards). Run it **before** `start.sh`, or stop any running server first: a second server on the same GPU probably does not fit on a 16 GB card.

```sh
./scripts/verify.sh --variant tq1 --work-dir <work dir> --model <model file> --smoke
```

Required: the server loads the model, answers the question "What is 12 times 12? Answer with the number only.", and, for tq1, gives the **same text** with `GGML_TQ1K=0`. We expect an answer containing `144`, but that is a warning, not a required result: if it is missing, `verify.sh` prints a WARNING and its last line says that the required checks passed but warnings were printed (not a clean pass). Report it and do not change settings to make it go away. The tok/s it prints come from one short request and are not a benchmark. If the answer differs between kernel on and off, **stop and report**; do not change settings to make it pass.

## 5. Run

```sh
./scripts/start.sh --variant tq1 --work-dir <work dir> --model <model file>     # after verify.sh and verify.sh --smoke; add --dry-run to only print the command
```

- For `tq1` it sets `GGML_TQ1K=1 GGML_TQ1K_RPW1=1 GGML_TQ1K_RPWN=4`. **Do not start the tq1 server without them.** Without them the patch uses `RPW1=4`, `RPWN=2`, which we did not measure. `GGML_TQ1K=0` switches the patch's kernel off.
- For `q2` nothing is set; the patch has no runtime switch.
- Fixed flags: `-ngl 99 -fa on -ctk f16 -ctv f16 -c 81920 -np 1 -b 2048 -ub 1024 -t 8 --jinja --reasoning-format deepseek --no-webui --cache-ram 0 -fit off`, host `127.0.0.1`. These are the flags of our 32-prompt equality runs (except the `q2.patch` equality run on the RTX 5090, which used `-c 132096`) and of the path B speed runs on the RTX 5060 Ti; the other speed runs used the context window named in each README table row, and path A on the RTX 5090 used `-ub 2048` (see `README.md`, "Settings that matter").
- If `install.sh` took CUDA from outside `PATH`, it recorded the folder (as an absolute path) as `cuda_home=` in `BUILD-INFO.txt`, and `start.sh` (and `verify.sh --smoke`, which starts the server through `start.sh`) puts that toolkit's `lib64` in front of `LD_LIBRARY_PATH` for the server process only (nothing else changes; this lookup has so far been checked offline only, see the status above). If you start a server without `--work-dir`, or `nvcc` was on `PATH` but the CUDA libraries are not on the loader path, and you see `error while loading shared libraries: libcudart.so.13`, set `LD_LIBRARY_PATH` to the toolkit's `lib64` directory in your own shell. That is a shell variable, not a system change.
- Optional speed card, only when asked: with the server running, run the `aktor-verify` command from the README section "Check your speed" (pinned `@v0.1.7`, needs `uv`, run from the repository folder; for the Q2 file pass that file to `--weights`). It writes a new `aktor-receipt-<date>-<id>/` folder and never overwrites. Exit `0` pass, `2` sanity check failed (report it), `1` tool error. `aktor.json` holds no expected or reference speed, so exit `3` does not occur and the card shows no comparison. Never edit `receipt.json`. Do not publish the numbers as ours.
- Smoke test of a running server: `curl -s http://127.0.0.1:8080/v1/models`, then one short `/v1/chat/completions` request.
- The DFlash2 drafter is optional, not included and a separate download; see `README.md` for the flags and for the two files that exist: the earlier file we measured with (SHA-256 `1a25c568…`) and the file offered on 18 December 2026 (SHA-256 `d169ad33…`), which we checked for equal output against the earlier file in two installation tests (one `tq1`, one `q2`, each on one RTX 5060 Ti) and for which we have no speed figure. A drafter changes the output (see `README.md`, "What we verified"): compare a run with a drafter only against a run with the same drafter. Check the SHA-256 of the drafter you use, report it, and publish no speed number for it as ours.

## 6. Stop conditions: stop and report, do not work around

- Any SHA-256 or size mismatch (repository files, LoyalAI patch, model, repacked file, added files).
- `git rev-parse HEAD` of the llama.cpp checkout is not the pinned commit.
- `git apply --check` fails for either patch.
- No GPU with compute capability `12.0`, or fewer GiB free than needed.
- The work directory or an output file already exists. Use a new path. Never delete or overwrite to make room.
- The converter or `verify.sh` reports an error, or the tq1 answers differ with the kernel on and off.
- Anything would need `sudo`, a driver, CUDA or system change.

## 7. Report

Report: GPU name and compute capability, CUDA and compiler versions, path (A or B), llama.cpp commit, the SHA-256 of the model file used (and of the drafter file, if one was used), the output of `verify.sh` (with `--smoke` if you ran it), and anything you did not run. Say plainly what is untested: other GPUs and architectures, both patches together, DGX Spark, Mac, Windows. Do not publish speed numbers of your own as ours, and do not call a result verified if a check was skipped.
