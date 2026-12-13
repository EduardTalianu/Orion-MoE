# Betelgeuse-Blackwell

Windows + NVIDIA Blackwell (`sm_120`) fork of [Betelgeuse-AI/Betelgeuse](https://github.com/Betelgeuse-AI/Betelgeuse) (based on upstream commit `957ba27`).

## Key Additions

### 1. Native NVIDIA Blackwell (`sm_120`) CUDA Support
- [`src/CMakeLists.txt`](src/CMakeLists.txt): Targets `CUDA_ARCHITECTURES 120` for native `sm_120` kernels (e.g., RTX 50-series Blackwell GPUs).
- [`ggml/src/ggml-cuda/ggml-cuda.cu`](ggml/src/ggml-cuda/ggml-cuda.cu): Enables custom CUDA op dispatch (`GGML_OP_CUSTOM`) on `GGML_CUDA_CC_BLACKWELL` alongside Ampere (`GA10X`).
- [`ggml/src/ggml-cuda/lightning-indexer.cu`](ggml/src/ggml-cuda/lightning-indexer.cu): Enables the CUDA lightning-indexer kernel on `GGML_CUDA_CC_BLACKWELL`.

### 2. Watch-Your-Norms Eq. 4 (`token_alpha` via `BEL_MOE_NORM_K`)
Implements training-free, per-token MoE router weight normalization (`token_alpha`, Eq. 4 from Ebing & Glavaš, EMNLP 2026 — *"Watch Your Norms: On Test-Time Expert Reduction in Multilingual MoEs"*) in both the single-token decode path and batched MoE path:
- [`src/models/qwen4exp.cpp`](src/models/qwen4exp.cpp)
- [`src/llama-graph.cpp`](src/llama-graph.cpp)

When `BEL_MOE_NORM_K=<k_train>` is set in the environment (and `k_train != n_expert_used`), routed expert weights are normalized by the sum of the top-`k_train` router probabilities ($w_i = p_i / S_{k_{\text{train}}}$) instead of top-`r` ($S_r$), leaving shared experts (`ffn_shexp`) untouched:
- With `r > k_train` (e.g., `r=16` on a `k_train=8` model), the top-8 experts keep their trained weight scale instead of being diluted.
- With `r < k_train` (e.g., `r=4` or `6`), renormalization norm overshoot is prevented.
- When `BEL_MOE_NORM_K` is unset or equals `n_expert_used`, behavior is an exact no-op.

### 3. Windows Launcher Scripts (`scripts/windows/`)
Pre-configured Windows scripts for running `Qwen4-35B-A3B-abliterated` (`UD-Q4_K_M`) with `150K` (`153,600`) BasinKV (`nvfp4/nvfp4`), `16` active routed experts (`--override-kv qwen4exp.expert_used_count=int:16` + `BEL_MOE_NORM_K=8`), and `Sagittarius-A` DFlash2 speculative decoding on a 12 GB GPU (`--n-cpu-moe 30`):
- [`scripts/windows/run-server.bat`](scripts/windows/run-server.bat)
- [`scripts/windows/run-betelgeuse-dsh.bat`](scripts/windows/run-betelgeuse-dsh.bat) (launches server + DeepSeek Harness)
- [`scripts/windows/stop-betelgeuse.bat`](scripts/windows/stop-betelgeuse.bat) / [`scripts/windows/stop-betelgeuse.ps1`](scripts/windows/stop-betelgeuse.ps1)

To revert to stock 8-expert routing, remove `--override-kv qwen4exp.expert_used_count=int:16` from `run-server.bat` (at `r=8`, `BEL_MOE_NORM_K=8` is a no-op).

## Quick Build (Windows, MSVC 2022 + Ninja + CUDA 13 / CCCL)

```bat
call "C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\VC\Auxiliary\Build\vcvars64.bat"
cmake -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DGGML_CUDA=ON -DGGML_CUDA_FA_ALL_QUANTS=ON
cmake --build build --target llama bel-server -j
```
