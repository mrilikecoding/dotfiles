---
name: model-dispatch
description: >
  Use when choosing or overriding the model for a subagent dispatch, council
  advisor, or any delegated child call, and when balancing cost against
  capability for a specific task. Also use for fallback selection after a
  quota or availability failure, or when routing bulk work to the free
  llm-orc tier.
---

# Model Dispatch

Tier doctrine lives in the pi-subagents skill (`references/prompting-and-roles.md`);
this guide maps those tiers to the concrete fleet and gives the selection
procedure. Prices are $/Mtok from `~/.pi/agent/models-store.json` (opencode-go)
and drift — refresh with `/subagents-refresh-provider-models opencode-go`
before relying on exact numbers.

## Fleet tiers

| Tier | Models (in/out $/Mtok) | Use for |
| --- | --- | --- |
| Ultra-cheap (~0.15/0.5) | mimo-v2.5 (0.14/0.28), glm-5.3-flash, qwen3.8-flash, deepseek-v4-flash, hy3 | scouts, summarizers, fan-out voters — anything whose output the parent verifies cheaply |
| Cheap-mid (0.2–0.5/1–2) | gpt-5.6-luna, longcat-2.0, minimax-m3, mimo-v2.5-pro, qwen3.7-plus, qwen3.6-plus | workers on bounded, well-specified edits; batch review of small diffs |
| Capable (0.7–1/2–4) | deepseek-v4-pro (0.66/1.98), hy4-preview, kimi-k2.7-code (0.95/4, code-tuned, 262k max out), kimi-k2.6 | single-writer implementation; serious code review (high thinking) |
| Top reasoning (1.4+/4.4+) | glm-5.3 (1.4/4.4), grok-4.6, qwen3.7-max, kimi-k3 (3/15) | bounded read-only oracle/critic ONLY; never an autonomous root |
| Free | llm-orc:agentic-tier-cheap-general ($0, 40k ctx, 4k out) | bulk generation/review on the serve; parent verifies output |

The parent/orchestrator stays on the session default (currently
deepseek-v4-pro, chosen for 1M context and 0.022 cacheRead under the
delegate-near-always doctrine) — never downgrade the parent to save cost.

## Selection procedure

1. Classify the child's failure mode. If a wrong output is cheap for the
   parent to catch (short notes, votes, summaries), take the ultra-cheap tier.
   If failure is silent (a missed bug in review, a bad architectural verdict),
   pay for capability — or add a second cheap voter instead of one expensive
   one.
2. Estimate token shape. Long generation (code writing) is dominated by
   output price; review is dominated by input price — favor high cacheRead
   discounts (deepseek-v4-flash 0.003, mimo ~0.003) for big-context review.
3. Prefer the cheapest tier whose failure the parent can recover, then
   escalate once on evidence of insufficiency. Do not start at top tier.
4. Bulk/parallel work with a low quality bar: llm-orc free tier first, with
   explicit user go before anything that spends money or runs paid APIs.
5. One model per launch. On quota/availability failure, surface it and let
   the parent or operator relaunch explicitly with an alternate from the same
   tier; do not auto-retry or silently switch providers.

## Wiring (deployment policy)

- Persistent mapping: `subagents.agentOverrides` in `~/.pi/agent/settings.json`
  (user scope, applies everywhere); project settings win per repo. Example:

  ```json
  {
    "subagents": {
      "agentOverrides": {
        "scout":    { "model": "opencode-go/glm-5.3-flash" },
        "worker":   { "model": "opencode-go/kimi-k2.7-code" },
        "reviewer": { "model": "opencode-go/kimi-k2.7-code", "thinking": "high" },
        "oracle":   { "model": "opencode-go/kimi-k3" }
      }
    }
  }
  ```

- Per-run override: `/run reviewer[model=opencode-go/kimi-k2.7-code] "..."`.
- Verify the live mapping: `/subagents-models`. Actual spend: `/subagent-cost`.
- Constrain to approved models: `subagents.modelScope` with `enforce: true`.
