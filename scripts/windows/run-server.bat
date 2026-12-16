@echo off
setlocal
set "MODEL_DIR=%~dp0models\UD-Q4_K_M"
set "DRAFT_FILE=%~dp0drafts\Qwen4-35B-A3B-DFlash2-MXFP4.gguf"
set "BEL_MOE_NORM_K=8"
> "%TEMP%\betelgeuse-active-profile.txt" echo qwen4-35b-a3b-abliterated:16exp
"%~dp0bin\bel-server.exe" ^
  -m "%MODEL_DIR%\Qwen4-35B-A3B-abliterated-UD-Q4_K_M-00001-of-00002.gguf" ^
  --ple "%MODEL_DIR%\Qwen4-35B-A3B-abliterated-UD-Q4_K_M-00002-of-00002.gguf" ^
  --alias qwen4-35b-a3b-abliterated ^
  --host 127.0.0.1 --port 8080 ^
  -c 153600 -b 256 -ub 256 -np 1 -ngl 99 -fa on -t 6 ^
  -ctk nvfp4 -ctv nvfp4 --kv-host-mib 2048 --kv-hot-mib 64 ^
  --prefill-min-tokens 4096 --prefill-ubatch 4096 -kvu ^
  --load-mode none --lazy-mode on --cache-ram 0 --no-warmup --fit off ^
  --n-cpu-moe 40 ^
  -ot "per_layer_token_embd\.weight=CPU" ^
  --moe-cache-mib 6400 --moe-cache-cpu-share 0 --moe-profile "%~dp0moe-profile-16exp.mchp" ^
  --spec-type draft-dflash2 -md "%DRAFT_FILE%" -ngld 99 -ctkd bf16 -ctvd bf16 ^
  --spec-draft-n-ubatch 64 --spec-draft-n-max 7 --spec-draft-n-min 1 ^
  --spec-draft-p-min 0 --spec-draft-adaptive --spec-verify batched ^
  --min-p 0 --backend-sampling --spec-draft-backend-sampling ^
  --override-kv qwen4exp.expert_used_count=int:16 ^
  --cuda-graph-min-free-mib 96 %*
