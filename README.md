# Orion-MoE

Windows & NVIDIA Blackwell (`sm_120`) MoE inference engine built on [Betelgeuse-AI/Betelgeuse](https://github.com/Betelgeuse-AI/Betelgeuse) (`957ba27`), featuring Watch-Your-Norms `token_alpha` (`BEL_MOE_NORM_K`) test-time expert scaling, unified dynamic MoE caching for 12 GB GPUs, NVFP4 BasinKV, DFlash2 speculative decoding, and Windows / DeepSeek Harness launchers.

> For the original upstream documentation, see [`README-UPSTREAM.md`](README-UPSTREAM.md) and [`LICENSE`](LICENSE).

---

## Key Additions

### 1. Native NVIDIA Blackwell (`sm_120`) CUDA Support
- [`src/CMakeLists.txt`](src/CMakeLists.txt): Targets `CUDA_ARCHITECTURES 120` for native `sm_120` kernels (RTX 50-series Blackwell GPUs).
- [`ggml/src/ggml-cuda/ggml-cuda.cu`](ggml/src/ggml-cuda/ggml-cuda.cu): Enables custom CUDA op dispatch (`GGML_OP_CUSTOM`) on `GGML_CUDA_CC_BLACKWELL` alongside Ampere (`GA10X`).
- [`ggml/src/ggml-cuda/lightning-indexer.cu`](ggml/src/ggml-cuda/lightning-indexer.cu): Enables the CUDA lightning-indexer kernel on `GGML_CUDA_CC_BLACKWELL`.

### 2. Watch-Your-Norms Eq. 4 (`token_alpha` via `BEL_MOE_NORM_K`)
Implements training-free, per-token MoE router weight normalization (`token_alpha`, Eq. 4 from Benedikt Ebing & Goran Glavaš, EMNLP 2026 — *"Watch Your Norms: On Test-Time Expert Reduction in Multilingual MoEs"*) across both the single-token decode path and the batched MoE path:
- [`src/models/qwen4exp.cpp`](src/models/qwen4exp.cpp)
- [`src/llama-graph.cpp`](src/llama-graph.cpp)

When `BEL_MOE_NORM_K=<k_train>` is set in the environment (and `k_train != n_expert_used`), routed expert weights are normalized by the sum of the top-`k_train` probabilities ($S_{k_{\text{train}}}$) instead of top-`r` ($S_r$):

$$w_i = \frac{p_i}{S_{k_{\text{train}}}} \qquad (i = 1, \dots, r)$$

Shared experts (`ffn_shexp`) are left untouched:
- **Test-time expansion (`r > k_train`, e.g. `16` on an `8`-expert model):** preserves the trained weight scale of the top-8 experts rather than diluting them by $S_8 / S_{16}$, while adding experts `9..16` with their natural tail weights.
- **Test-time reduction (`r < k_train`, e.g. `4` or `6`):** eliminates renormalization norm overshoot.
- **Stock routing (`BEL_MOE_NORM_K` unset or equal to `n_expert_used`):** exact no-op.

### 3. Resilient & Persistent Unified MoE Cache (`src/llama-moe-cache.*`, `src/llama-context.cpp`)
- **Resized snapshot restore (`restore_snapshot`):** Previously, when `exit_prefill_phase()` clamped the restored MoE cache size to fit remaining VRAM, any change in slot count (`sg.n_slots != g.n_slots`) silently skipped restoration and wiped the entire cache. `restore_snapshot()` now retains the top `min(g.n_slots, sg.n_filled)` hottest/MRU ClassLRU experts across size changes instead of dropping them.
- **Persistent hot-expert cache profiles (`MCHP` v1 via `--moe-profile` / `BEL_MOE_CACHE_PROFILE`):** Wires `llama_context_params::moe_profile_path` to serialize decayed CRF expert rankings periodically (every `4096` small-batch lookups), on prefill snapshots, and on shutdown, and bulk pre-warms GPU cache slots in frequency order on startup (`3,407` slots pre-warmed in `~234 ms`, cutting first-prompt cold wall time from `10.63 s` to `5.36 s` and lifting `ubatch > 8` hit rate from `17.56%` to `29.33%`).

---

## Verified Benchmarks (RTX 5070 Ti Laptop, 12 GB VRAM, 64 GB RAM)

Model: `Qwen4-35B-A3B-abliterated` (`UD-Q4_K_M`) + `Sagittarius-A` DFlash2 (`MXFP4`) + host-backed NVFP4 BasinKV (`--n-cpu-moe 30`, `--moe-cache-mib 1536`).

| Configuration | Coding (`no think`) | Prose (thinking) | 5K Prefill (`5,235` tok) | 5K Post-Prefill Gen | Peak VRAM |
| :--- |---:|---:|---:|---:|---:|
| **8 experts @ 256K** (stock, `--n-cpu-moe 30`, `1536 MiB` cache) | `67.20 tok/s` | `40.14 tok/s` | `1,800.63 tok/s` | `52.81 tok/s` | `11,216 / 12,227 MiB` |
| **16 experts @ 256K** (standard norm, `--n-cpu-moe 30`, `1536 MiB`) | `36.28 tok/s` | `25.71 tok/s` | `665.24 tok/s` | `29.87 tok/s` | `11,381 / 12,227 MiB` |
| **16 experts @ 150K + `BEL_MOE_NORM_K=8`** (`--n-cpu-moe 30`, `1536 MiB`) | `36.81 tok/s` | `27.09 tok/s` | `1,649.34 tok/s` | `24.68 tok/s` | `11,153 / 12,227 MiB` |
| **16 experts @ 150K + `BEL_MOE_NORM_K=8`** (`--n-cpu-moe 40`, `6000 MiB` unified cache) | `68.67 tok/s` | `43.61 tok/s` | **`1,855.47 tok/s`** | `42.48 tok/s` | `10,277 / 12,227 MiB` |
| **16 experts @ 150K + `BEL_MOE_NORM_K=8`** (`--n-cpu-moe 40`, `6400 MiB` cache + GPU sampling) | **`67.70 tok/s`** *(greedy)* | **`44.82 tok/s`** | `1,827.95 tok/s` | **`44.28 tok/s`** | **`10,687 / 12,227 MiB`** |
| **8 experts @ 150K** (stock, `--n-cpu-moe 40`, `6400 MiB` cache + GPU sampling) | **`79.66 tok/s`** *(greedy)* | **`63.70 tok/s`** | `1,864.26 tok/s` *(4,515 tok)* | `58.74 tok/s` | `10,643 / 12,227 MiB` |
| **8 experts @ 150K + `--prefill-ubatch 4096`** (`--n-cpu-moe 40`, `6400 MiB` cache + persistent `MCHP` profile) | **`81.10 tok/s`** *(greedy; `85.8` cold-warmed)* | `62.50 tok/s` | **`2,071.79–2,138.64 tok/s`** *(4,515 tok)* | **`63.75 tok/s`** | **`10,770 / 12,227 MiB`** |

---

## Windows Launcher Scripts (`scripts/windows/`)

Pre-configured scripts for running Betelgeuse standalone or wired into DeepSeek Harness (DSH):
- [`scripts/windows/run-server.bat`](scripts/windows/run-server.bat): Launches `bel-server.exe` on `127.0.0.1:8080` with `Qwen4-35B-A3B-abliterated` (`UD-Q4_K_M`), `150K` (`153600`) BasinKV (`nvfp4/nvfp4`), unified `6400 MiB` dynamic MoE cache (`--n-cpu-moe 40 --moe-cache-mib 6400 --moe-cache-cpu-share 0`), `--prefill-ubatch 4096`, persistent `--moe-profile`, GPU backend sampling (`--min-p 0 --backend-sampling --spec-draft-backend-sampling`), `16` active routed experts (`--override-kv qwen4exp.expert_used_count=int:16`), `BEL_MOE_NORM_K=8`, and `Sagittarius-A` DFlash2.
- [`scripts/windows/run-server-8exp.bat`](scripts/windows/run-server-8exp.bat): Stock `8`-expert variant (clears `BEL_MOE_NORM_K`, omits the 16-expert `--override-kv`, uses `moe-profile-8exp.mchp`, same 150K / `6400 MiB` / `ubatch 4096` / DFlash2 tuning).
- [`scripts/windows/run-betelgeuse-dsh.bat`](scripts/windows/run-betelgeuse-dsh.bat): Starts the 16-expert server if needed (automatically restarts port `8080` if another profile is running via `%TEMP%\betelgeuse-active-profile.txt`), warms the PLE shard in the background, and launches DeepSeek Harness.
- [`scripts/windows/run-betelgeuse-8exp-dsh.bat`](scripts/windows/run-betelgeuse-8exp-dsh.bat): Stock `8`-expert DeepSeek Harness launcher with automatic profile switching and background PLE prefault.
- [`scripts/windows/prefault-ple.ps1`](scripts/windows/prefault-ple.ps1): Streams the 11.52 GB PLE shard (`00002-of-00002.gguf`) into the Windows OS file cache at `BelowNormal` priority in the background when system RAM is at least 40 GiB.
- [`scripts/windows/stop-betelgeuse.bat`](scripts/windows/stop-betelgeuse.bat) / [`scripts/windows/stop-betelgeuse.ps1`](scripts/windows/stop-betelgeuse.ps1): Cleanly stops `bel-server.exe` and clears `%TEMP%\betelgeuse-active-profile.txt`.

### Toggling Active Experts or `token_alpha`
- **Revert to stock 8 experts:** remove `--override-kv qwen4exp.expert_used_count=int:16` from `run-server.bat` (`BEL_MOE_NORM_K=8` is a no-op when `n_expert_used == 8`).
- **Compare 16 experts without `token_alpha`:** remove or comment out `set "BEL_MOE_NORM_K=8"` in `run-server.bat`.

---

## Building on Windows (MSVC 2022 + Ninja + CUDA 13 / CCCL 3.3.4)

```bat
call "C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\VC\Auxiliary\Build\vcvars64.bat"
cmake -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DGGML_CUDA=ON -DGGML_CUDA_FA_ALL_QUANTS=ON -DGGML_CUDA_CCCL_VERSION=v3.3.4
cmake --build build --target llama bel-server bel-cli -j
```

> `-DGGML_CUDA_CCCL_VERSION=v3.3.4` is required on CUDA 13.1 so `CUB_VERSION == 300304` enables `GGML_CUDA_QSA_SELECTOR` for tiled QSA (`--kv-host-mib` / `BEL_QSA_HOST_MIB`).
