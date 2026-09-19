---
name: llm-orc-bridge
description: >
  Connect pi to a remote llm-orc serve as a capability platform.
  Use this skill when you want to design ensembles with a hosted model
  (like kimi) and deploy them to a local llm-orc serve (e.g., on an
  ng-mini) for cheap, verified execution. Also use when you need to
  list, create, update, delete, or invoke llm-orc ensembles remotely.
  The skill provides REST API tools and a pi extension for full
  ensemble lifecycle management.
---

# llm-orc Bridge

Connect pi to a remote llm-orc serve.

## Prerequisites

- An llm-orc serve running somewhere reachable (e.g., ng-mini on tailnet)
- The pi extension loaded (see Setup)

## Setup

### 1. Configure the llm-orc provider in pi

Add to `~/.pi/agent/models.json`:

```json
{
  "providers": {
    "llm-orc": {
      "baseUrl": "https://llm-orc.homelab.nate.green/v1",
      "api": "openai-completions",
      "apiKey": "dummy",
      "compat": {
        "supportsDeveloperRole": false,
        "supportsReasoningEffort": false,
        "supportsUsageInStreaming": true
      },
      "models": [
        {
          "id": "agentic-tier-cheap-general",
          "name": "llm-orc agentic serving",
          "reasoning": true,
          "input": ["text"],
          "contextWindow": 40960,
          "maxTokens": 4096,
          "cost": { "input": 0, "output": 0, "cacheRead": 0, "cacheWrite": 0 }
        }
      ]
    }
  }
}
```

Add auth to `~/.pi/agent/auth.json`:

```json
{
  "llm-orc": { "type": "api_key", "key": "dummy" }
}
```

### 2. Use llm-orc as a model provider

```bash
pi --provider llm-orc --model agentic-tier-cheap-general --api-key dummy
```

### 3. The extension is global and auto-discovered

The bridge extension lives at `~/.pi/agent/extensions/llm-orc-bridge.ts`
(global scope — auto-discovered in every project, no `-e` flag needed).
This is the full lifecycle surface: CRUD tools that write to the serve's
local ensembles dir are available wherever you spin up a shell, because
the serve is a remote capability platform independent of any repo.

Extensions in `~/.pi/agent/extensions/` hot-reload with `/reload`.

## Available Tools (when extension is loaded)

### Discovery
- `llm_orc_list` — List all ensembles
- `llm_orc_get` — Get ensemble config
- `llm_orc_models` — List router models (with load status)

### CRUD
- `llm_orc_create` — Create ensemble (name, description, agents as JSON array, optional from_template)
- `llm_orc_update` — Update ensemble (dry_run=true by default; previews only, does not merge into YAML yet)
- `llm_orc_delete` — Delete ensemble (requires confirm=true)

### Execution
- `llm_orc_invoke` — Run ensemble with input
- `llm_orc_validate` — Validate config without running
- `llm_orc_runnable` — Check if ensemble can run
- `llm_orc_pull` — Load model onto router

### Commands
- `/llm-orc-status` — Server health check
- `/llm-orc-ensembles` — List ensembles (human-readable)
- `/llm-orc-models` — List models (human-readable)

## Typical Workflow

1. **Design with hosted model:** Use kimi (or other fast model) to design an ensemble.
2. **Deploy to mini:** Use `llm_orc_create` to deploy the ensemble to the llm-orc serve.
3. **Validate:** Use `llm_orc_validate` to check the config.
4. **Invoke:** Use `llm_orc_invoke` to run it (cheap, local, verified).

## Environment Variables

- `LLM_ORC_URL` — Base URL of the llm-orc serve (default: `https://llm-orc.homelab.nate.green`)

## REST API Endpoints

The serve exposes these REST endpoints:

| Method | Path | Purpose |
|--------|------|---------|
| GET | `/health` | Health check |
| GET | `/api/ensembles` | List ensembles |
| GET | `/api/ensembles/{name}` | Get ensemble config |
| POST | `/api/ensembles` | Create ensemble |
| PUT | `/api/ensembles/{name}` | Update ensemble |
| DELETE | `/api/ensembles/{name}` | Delete ensemble |
| POST | `/api/ensembles/{name}/execute` | Run ensemble |
| POST | `/api/ensembles/{name}/validate` | Validate ensemble |
| GET | `/api/ensembles/{name}/runnable` | Check runnable |
| GET | `/api/models` | List models |
| POST | `/api/models/{name}/pull` | Load model |
| POST | `/v1/chat/completions` | OpenAI-compatible chat |
| POST | `/v1/embeddings` | OpenAI-compatible embeddings |

## Known Limitations

- Update endpoint previews/backups but does not yet merge changes into YAML
- All CRUD goes to the serve's current working directory
- No project switching without restarting the serve
- Execute blocks until completion (no streaming)

## Version

This skill matches llm-orc v0.20.4+.
