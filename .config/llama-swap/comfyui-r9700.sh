#!/usr/bin/env bash
# Launch ComfyUI on the R9700 as the llama-swap-managed `comfyui_auto` model.
#
# Executed as a llama-swap child with the listen port as $1 (${PORT} is
# substituted by llama-swap before exec). Reached from a browser at
# http://127.0.0.1:9090/comfyui/.
#
# Carries over the two safeguards from the retired systemd units:
#   1. Torch device-order guard (from comfyui-big-guard.sh): torch
#      enumeration is REVERSE of rocm-smi order -- cuda:0 = 9070 XT,
#      cuda:1 = R9700. Aborts if the order flips, so ComfyUI can never
#      silently land on the wrong card (2026-12-07 MES-hang incident,
#      ~/Developer/homelab/INCIDENT-2026-12-07-r9700-gpu-hang-freeze.md).
#      The VRAM-idle check is deliberately NOT repeated here: the matrix
#      router (routing.router.settings.matrix in llama-swap.yaml) evicts
#      the R9700 LLM engines before this script runs.
#   2. Host-RAM cap (from comfyui.service.d/memlimit.conf; niri was OOM-
#      killed 2026-12-08 when dynamic VRAM offload ballooned host RAM):
#      run in a named transient user scope. systemd-run execs the command
#      into the scope, so llama-swap's SIGTERM/SIGKILL on unload reaches
#      ComfyUI directly (no orphaned GPU tenant, unlike the docker case).
set -euo pipefail

port="${1:?usage: comfyui-r9700.sh PORT}"

export MIOPEN_FIND_MODE=2
# gfx1201 (RDNA4) has no MLIR attention solutions yet
export TORCH_ROCM_AOTRITON_ENABLE_EXPERIMENTAL=1
export PYTORCH_CUDA_ALLOC_CONF=expandable_segments:True

name=$(/usr/bin/python3.14 -c "import torch; print(torch.cuda.get_device_properties(1).name)")
case "$name" in
    *R9700*) ;;
    *)
        echo "comfyui-r9700: torch cuda:1 is '$name', expected R9700 — device order flipped; refusing to start" >&2
        exit 1
        ;;
esac

base="$HOME/.local/state/comfyui"

exec systemd-run --user --scope --quiet --unit=comfyui-r9700 \
    -p MemoryHigh=18G -p MemoryMax=22G \
    /usr/bin/comfyui \
    --base-directory "$base" \
    --database-url "sqlite:///$base/user/comfyui.db" \
    --listen 127.0.0.1 \
    --port "$port" \
    --use-pytorch-cross-attention \
    --cuda-device 1 \
    --reserve-vram 1