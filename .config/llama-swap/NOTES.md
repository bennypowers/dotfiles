# llama-swap research notes

Benchmarks, tuning history and experiments behind `llama-swap.yaml` and
`radiance/`. Config comments stay descriptive; this file holds the why.

## Model storage consolidation (2026-12-08)

- The radiance container lives at `~/.cache/radiance/hf/StillDeadcode/
  qwen4-35b-a3b-iqr-v4/` (radiance's download-dir, hfget layout); `~/models`
  is gone. Both `radiance/*.yaml` use the repo id
  `StillDeadcode/qwen4-35b-a3b-iqr-v4`. The hub repo holds all 14 rungs
  (634 GiB); hfget always ends in exit 3 ("does not fit") and radiance then
  serves the local copy -- verified by test boot on the 9070 ("serving the
  copy fetched before"). This hinges on the hand-written
  `.hfget-manifest` in the container dir (single line: the LFS oid of the
  iq4r file, matching its verified sha256); without it radiance REFUSES to
  start (tested). CAVEAT: once free space on /home exceeds ~594 GiB, startup
  would fetch the 13 missing rungs instead -- revisit then (single-rung repo
  upstream, or fall back to the absolute .rad path).
- Qwen3.6 is obsolete and purged (~121 GB freed, /home 85% -> 78%): the
  old `~/Developer/homelab/ollama/models` dir (incl. the two unrecoverable
  custom 27B quants and a sha256-verified duplicate of the unsloth Q8_0),
  the `unsloth/Qwen3.6-35B-A3B{,-MTP}-GGUF` hub-cache entries, and the
  strata Qwen3.6 hardlinks + MTP extraction. Strata keeps the
  Qwen3.8-Flash-Next IQ3_XXS shards, packs and history for a possible
  future qwen4-on-strata experiment.
- Kept untouched: comfy models (`~/.local/state/comfyui`), kokoro-onnx,
  and the in-use hub entries (Qwen3.8-27B, Qwen4-35B, DFlash2, ISTA).
  The old `homelab/ollama` llama-swap/models.ini files are stale; current
  configs live here and reference only hub-cache paths.

## ComfyUI on the R9700 (llama-swap-managed, 2026-12-08)

Design: one ComfyUI instance, on the R9700, on demand, managed by llama-swap
as the reserved id `comfyui_auto` (served at `/comfyui/`). Replaces the two
systemd units (`comfyui.service` on the 9070, `comfyui-big.service` on the
R9700; both disabled, files kept on disk). Invariant: qwen and ComfyUI never
share the R9700.

- Router: matrix, not groups. Every model is in exactly one set, so each
  request maps to one allowed combination:
  - `r9700-llm`: any R9700 LLM, alone (evicts ComfyUI and the 9070);
  - `comfy-r9700`: ComfyUI (R9700) coexists only with qwen4 on the 9070.
  Groups could not express this: `swap: true` would make comfy and qwen4-9070
  evict each other (ping-pong) in comfy-mode.
- Launcher: ~/.config/llama-swap/comfyui-r9700.sh (next to the yaml). Keeps
  the torch device-order guard (cuda:1 = R9700; 2026-12-07 MES-hang incident)
  and the 18G/22G host-RAM cap (niri OOM 2026-12-08) via a named transient
  user scope (`comfyui-r9700.scope`). systemd-run execs into the scope, so
  llama-swap's kill path reaches ComfyUI directly.
- Verified 2026-12-08: /comfyui/ load evicted qwen4-r9700 (matrix log),
  ComfyUI healthy in ~7 s on the substituted ${PORT}, and a subsequent pi
  request evicted ComfyUI again. ttl: 0 because websocket traffic does not
  reset the TTL (a long render would look idle).
- Usage caveat: while pi is actively requesting qwen4 under llm-mode, every
  request evicts ComfyUI. Flip to comfy-mode (profile pin moves qwen4 to the
  9070) BEFORE opening a comfy tab -- that is the noctalia plugin's job.
  The comfy-mode path then loads the still-UNTESTED qwen4-35b-a3b-9070
  entry (24 GiB host-RAM expert parking).
- Open items: test the 9070 radiance entry; the noctalia toggle; consider
  deleting the retired systemd units, comfyui-big-guard.sh and
  ~/Developer/homelab/scripts/comfyui-r9700.sh (superseded, moved here)
  once comfy-mode is proven.

## Qwen3.8 27B (llama-server, Vulkan1, R9700)

### MTP draft size (2026-11-26)
- n3 vs n2: +2-3% decode at 16K, +5% at ~185K depth; acceptance 53-59% vs
  64-72% -- every extra draft pays at depth because verification is one flat
  FA pass. n4 loses. Exact output either way.

### KV cache quant
- q8_0 K+V kept. A q4_0 V cache measured +2.7% decode at 64K depth and
  ~4 GiB less KV at 262k (30.5 -> 26.5 GiB resident), but the quality cost at
  long depth is unmeasured. If VRAM pressure ever shows up, that is the lever
  to try first -- with a KLD run against a q8_0 reference before adopting it.

### Long-context numbers (2026-11-26, patched 1.0.0, ~185K depth, 256-token decodes)
- 52 t/s decode on a stable prompt vs 22 without MTP; a turn that appends to
  the prompt lands 31-50 t/s (slot restore from the host prompt cache,
  independent of --ctx-checkpoints and --spec-draft-vocab).
- 185K prefill ~510-540 t/s; the KV-slice patch adds +7% to prefill at depth
  (pp4096@200K 251 -> 268 t/s).
- ub 512 vs 1024, FA_KV_SLICE tuning and a 32K draft subset all made no
  difference or lost.

### Vulkan vs ROCm
- Same binary on ROCm1: 47 t/s at 16K, 22 t/s at 185K depth, prefill 267 vs
  510 -- ROCm roughly halves it. Vulkan1 wins for this model.

## Inkling 2 Mini (Saber, R9700)

Measured 2026-11-27 (pack Launch80/Inkling-2-Mini-NVFP4-SABER, drafter
-DFlash2-SABER):
- Steady decode ~135 t/s (95-96 at 512 tokens, 102 at 1024, 117 at 2048).
- 8 concurrent: 291 t/s aggregate.
- Prefill 3.3k t/s (51.7K prompt = 18 s). No prefix caching: every turn
  re-prefills its prompt.
- TP=2 across both cards: ~150 t/s single, 365 aggregate, but pins the 16 GiB
  card (13.2/15.9 with the desktop inside) and cannot coexist with the 35B.
- Long-context quality above 16K unverified (needle test via /completions at
  51.7K failed; chat endpoint untested) -- hence the 32768 window in pi.

## Qwen4 35B-A3B on radiance (R9700)

- Spec-on decode: 241 t/s short-depth, ~150 t/s at 500K context; spec-off
  113 t/s short-depth, 100 t/s at 500K.
- 500K-depth bench (2026-12-06, needle at 90%, clean cold prefix): 503K
  prompt, prefill 7.0K t/s (71.6 s TTFT), decode 100 t/s spec-off / ~150 t/s
  spec 3 (512-tok decode 3.4 s; prose accepts ~2.1 tok/update vs ~3.1 on
  code). No decode degradation from depth (100 spec-off at 500K vs 113
  spec-off at short depth).
- KV pool at this config holds 958884 tokens: two concurrent 500K sequences
  fit; 8 x 500K does not (scheduler preempts under pressure).
- 1M context OOMs at startup: the i8 KV pool carves ~1.04M tokens of VRAM
  (/stats kv_tokens_total) which looks like it funds a full-context sequence,
  but per-seq admission/geometry at 8 x 1M breaks something upstream of the
  pool. A retry at 1M with max-num-seqs: 1 + smaller checkpoint-slots is
  worth attempting.
- checkpoint-slots default 320 pinned 19.8 GiB -> KFD stalls; capped at 32.
- DFlash2 block must be a power of two (conv mask): drafts 1/3 work
  (blocks 2/4), 2 = block 3 declares "unsupported", 7 = block 8 (the trained
  point) 503s at ~100K prompts and crashes the process at 500K -- do not use.

## Superseded: Strata experiment (stale, kept for history)

Original header TODO, no longer matching the config (35B now runs on
radiance; no Strata backend exists):

> Strata is NOT a llama.cpp fork. It is an independent C++ engine with its own
> kernels and server (src/, include/strata). setup.py downloads llama.cpp at a
> pinned commit only for ggml headers, gguf-py and mtmd (the image reader), so
> its version of those components moves independently.
>
> We ran Qwen3.6-35B-A3B on Strata only because llama.cpp's own MoE path was
> slower for this model today. Goal was comparable performance in the same
> engine, so both 27B and 35B run under llama.cpp and the Strata backend could
> be deleted. Benchmark 35B under llama.cpp against the Strata baseline; drop
> Strata when llama.cpp is within ~10% at the same quant and context. Axes:
> decode tg including MTP; prefill pp at 4K and 16K (gfx1201); aggregate
> throughput with parallel slots.
>
> Bench reference (Strata docs, Q4_K_XL):
>   R9700: 117.8 tg / 6220 pp4096 vs llama.cpp 82 / 3794
>   12 GB hybrid: 58-60 tg / ~2000 pp vs llama.cpp 48-52 / 1328