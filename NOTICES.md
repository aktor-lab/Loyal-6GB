# Provenance and changes

This project includes CUDA changes and a local converter from [Aktor Lab](https://github.com/aktor-lab). The project contributors are [Niklas Lenz (Nipale-ai)](https://github.com/Nipale-ai) and [Lasse (Maxrio9)](https://github.com/Maxrio9).

- [llama.cpp at 1f1e6cb2](https://github.com/ggml-org/llama.cpp/tree/1f1e6cb26a478c772d8d1c1d456f62ecd1a3be6c), copyright 2023–2026 The ggml authors. See the [MIT license](licenses/llama.cpp.txt) for upstream code, including context in the patches.
- [LoyalAI's Loyal 6GB release](https://huggingface.co/LoyalAI/loyal-6gb/tree/0508997ee518ecf7372cddf59200c83a694ab27f), based on [Qwen3.8-27B](https://huggingface.co/Qwen/Qwen3.8-27B) by the Qwen team. See the [upstream Apache 2.0 license](licenses/LoyalAI.txt), including the Alibaba Cloud copyright. Obtain the [LoyalAI runtime patch](https://huggingface.co/LoyalAI/loyal-6gb/blob/0508997ee518ecf7372cddf59200c83a694ab27f/runtime/llama-cpp-explicit-post.patch) directly from LoyalAI.

## Changes by Aktor Lab

- `patches/tq1.patch` modifies `ggml/src/ggml-cuda/convert.cu` and adds `tq1k.cuh` in the same folder. It introduces a CUDA matrix-vector kernel and runtime switches for TQ1_0.
- `patches/q2.patch` modifies `ggml/src/ggml-cuda/mmvq.cu` and adds `q2cfg.h` in the same folder. It configures row grouping and prefetch for Q2_0.
- `repack_q2.py` changes the on-disk representation of the original model's ternary tensors from TQ1_0 to Q2_0. It preserves their decoded weights. The metadata is copied from the original, so identify the converted file by its name and checksum.

This repository contains source patches and a conversion tool. Download the original model separately. The optional draft model is a separate artifact with its own terms: [Inco AI's Qwen3.8-27B-DFlash2-GGUF](https://huggingface.co/incoai/Qwen3.8-27B-DFlash2-GGUF) states Apache 2.0 on its model card (read on 19 December 2026; there is no separate license file in that repository). Its card asks to cite the DFlash 2 blog post by Inco AI and the DFlash paper by Chen, Liang and Liu (ICML 2026). The runtime patch from LoyalAI has no license header of its own and is part of LoyalAI's repository, which is under Apache 2.0.
