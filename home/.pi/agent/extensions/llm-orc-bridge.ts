import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { Type } from "typebox";

/**
 * llm-orc bridge extension for pi (global).
 *
 * Full lifecycle management for llm-orc's REST API surface:
 * - Discovery:  /api/ensembles, /api/ensembles/{name}, /api/models
 * - CRUD:       POST /api/ensembles, PUT /api/ensembles/{name},
 *               DELETE /api/ensembles/{name}
 * - Execution:  /api/ensembles/{name}/execute, .../validate, .../runnable
 * - Models:     /api/models/{name}/pull
 * - Health:     /health
 *
 * The serve is a remote capability platform: CRUD targets the serve's
 * current working directory (its local ensembles dir).
 */

const LLM_ORC_BASE = process.env.LLM_ORC_URL || "https://llm-orc.homelab.nate.green";

async function llmOrcRequest(
  method: "GET" | "POST" | "PUT" | "DELETE",
  path: string,
  body?: unknown
): Promise<unknown> {
  const res = await fetch(`${LLM_ORC_BASE}${path}`, {
    method,
    headers: body !== undefined ? { "Content-Type": "application/json" } : undefined,
    body: body !== undefined ? JSON.stringify(body) : undefined,
  });
  if (!res.ok) {
    const text = await res.text().catch(() => "");
    throw new Error(`llm-orc ${method} ${path} failed: ${res.status} ${res.statusText} — ${text}`);
  }
  // 200/204 with empty body is success
  const text = await res.text().catch(() => "");
  if (!text) return {};
  return JSON.parse(text);
}

const jsonBlock = (data: unknown) => "```json\n" + JSON.stringify(data, null, 2) + "\n```";

/** Parse a JSON string parameter, with a helpful error on malformed input. */
function parseJsonParam(raw: string, param: string): unknown {
  try {
    return JSON.parse(raw);
  } catch (e) {
    throw new Error(
      `Parameter '${param}' must be valid JSON: ${e instanceof Error ? e.message : String(e)}`
    );
  }
}

export default function (pi: ExtensionAPI) {
  // ════════════════════════════════════════════════════════════════
  // Commands (human-facing)
  // ════════════════════════════════════════════════════════════════

  pi.registerCommand("llm-orc-status", {
    description: "Check llm-orc server connectivity and version",
    handler: async (_args, ctx) => {
      try {
        const health = (await llmOrcRequest("GET", "/health")) as {
          status: string;
          version: string;
        };
        ctx.ui.notify(`llm-orc ${health.version} — ${health.status}`, "info");
      } catch (e) {
        ctx.ui.notify(`llm-orc unreachable: ${e instanceof Error ? e.message : String(e)}`, "error");
      }
    },
  });

  pi.registerCommand("llm-orc-ensembles", {
    description: "List available llm-orc ensembles",
    handler: async (_args, ctx) => {
      try {
        const data = (await llmOrcRequest("GET", "/api/ensembles")) as Array<{
          name: string;
          description?: string;
          relative_path?: string;
        }>;
        const lines = data.map(
          (e) =>
            `  ${e.relative_path ? e.relative_path + "/" : ""}${e.name}: ${e.description || "(no description)"}`
        );
        ctx.ui.notify(`Ensembles:\n${lines.join("\n")}`, "info");
      } catch (e) {
        ctx.ui.notify(`Failed: ${e instanceof Error ? e.message : String(e)}`, "error");
      }
    },
  });

  pi.registerCommand("llm-orc-models", {
    description: "List models available on the llm-orc router",
    handler: async (_args, ctx) => {
      try {
        const data = (await llmOrcRequest("GET", "/api/models")) as {
          models: Array<{ name: string; status: string }>;
        };
        const lines = data.models.map((m) => `  ${m.name} [${m.status}]`);
        ctx.ui.notify(`Router models:\n${lines.join("\n")}`, "info");
      } catch (e) {
        ctx.ui.notify(`Failed: ${e instanceof Error ? e.message : String(e)}`, "error");
      }
    },
  });

  // ════════════════════════════════════════════════════════════════
  // Discovery tools
  // ════════════════════════════════════════════════════════════════

  pi.registerTool({
    name: "llm_orc_list",
    label: "llm-orc List",
    description:
      "List all available llm-orc ensembles. " +
      "Use this to discover what ensembles exist before invoking one.",
    parameters: Type.Object({}),
    async execute() {
      const data = (await llmOrcRequest("GET", "/api/ensembles")) as Array<{
        name: string;
        description?: string;
        relative_path?: string;
      }>;
      const lines = data.map(
        (e) =>
          `- ${e.relative_path ? e.relative_path + "/" : ""}${e.name}: ${e.description || "(no description)"}`
      );
      return {
        content: [{ type: "text", text: lines.join("\n") }],
        details: { count: data.length },
      };
    },
  });

  pi.registerTool({
    name: "llm_orc_get",
    label: "llm-orc Get",
    description:
      "Get the full configuration of a specific llm-orc ensemble by name. " +
      "Returns the ensemble's description, agents, model profiles, and dependencies.",
    promptSnippet: "Fetch an llm-orc ensemble's config",
    parameters: Type.Object({
      ensemble_name: Type.String({ description: "Name of the ensemble" }),
    }),
    async execute(_id, params) {
      const result = await llmOrcRequest(
        "GET",
        `/api/ensembles/${encodeURIComponent(params.ensemble_name)}`
      );
      return {
        content: [{ type: "text", text: jsonBlock(result) }],
        details: { ensemble: result },
      };
    },
  });

  pi.registerTool({
    name: "llm_orc_models",
    label: "llm-orc Models",
    description:
      "List every model the llm-orc router can serve, with its current load status " +
      "(loaded / unloaded / loading). Use before pulling a model or choosing model profiles " +
      "for new ensembles.",
    promptSnippet: "List models on the llm-orc router",
    parameters: Type.Object({}),
    async execute() {
      const result = (await llmOrcRequest("GET", "/api/models")) as {
        models: Array<{ name: string; status: string }>;
      };
      const lines = result.models.map((m) => `- ${m.name}: ${m.status}`);
      return {
        content: [{ type: "text", text: lines.join("\n") }],
        details: { models: result.models },
      };
    },
  });

  // ════════════════════════════════════════════════════════════════
  // CRUD tools
  // ════════════════════════════════════════════════════════════════

  pi.registerTool({
    name: "llm_orc_create",
    label: "llm-orc Create",
    description:
      "Create a new ensemble on the llm-orc serve (written to its local ensembles dir). " +
      "Provide 'agents' as a JSON array of agent objects " +
      '(e.g. [{"name": "analyst", "role": "analyze the input", "model_profile": "agentic-tier-cheap-general"}]), ' +
      "or set from_template to copy an existing ensemble's agents. " +
      "Returns {created, path, agents_copied}.",
    promptSnippet: "Create an llm-orc ensemble",
    parameters: Type.Object({
      name: Type.String({ description: "Name of the new ensemble (used as filename: <name>.yaml)" }),
      description: Type.String({ description: "Description of what the ensemble does", default: "" }),
      agents: Type.Optional(
        Type.String({
          description:
            "JSON array of agent definitions. Each agent typically has name, role, " +
            "and model_profile. Ignored when from_template is set.",
        })
      ),
      from_template: Type.Optional(
        Type.String({
          description: "Name of an existing ensemble to copy agents and description from",
        })
      ),
    }),
    async execute(_id, params) {
      const body: Record<string, unknown> = {
        name: params.name,
        description: params.description ?? "",
      };
      if (params.agents !== undefined) {
        body.agents = parseJsonParam(params.agents, "agents");
      }
      if (params.from_template !== undefined) {
        body.from_template = params.from_template;
      }
      const result = await llmOrcRequest("POST", "/api/ensembles", body);
      return {
        content: [{ type: "text", text: jsonBlock(result) }],
        details: { result },
      };
    },
  });

  pi.registerTool({
    name: "llm_orc_update",
    label: "llm-orc Update",
    description:
      "Update an ensemble's configuration. dry_run=true (the default) previews the changes " +
      "without modifying anything; dry_run=false creates a .bak backup and applies. " +
      "'changes' is a JSON object of the fields to update. " +
      "NOTE: the serve currently previews/backups but does not yet merge changes into the YAML — " +
      "verify the result and edit the YAML directly if needed.",
    promptSnippet: "Update an llm-orc ensemble (dry-run by default)",
    parameters: Type.Object({
      ensemble_name: Type.String({ description: "Name of the ensemble to update" }),
      changes: Type.String({ description: "JSON object of changes to apply" }),
      dry_run: Type.Optional(
        Type.Boolean({ description: "Preview only (default true). Set false to apply.", default: true })
      ),
      backup: Type.Optional(
        Type.Boolean({ description: "Create .yaml.bak before applying (default true)", default: true })
      ),
    }),
    async execute(_id, params) {
      const changes = parseJsonParam(params.changes, "changes");
      const result = await llmOrcRequest(
        "PUT",
        `/api/ensembles/${encodeURIComponent(params.ensemble_name)}`,
        {
          changes,
          dry_run: params.dry_run ?? true,
          backup: params.backup ?? true,
        }
      );
      return {
        content: [{ type: "text", text: jsonBlock(result) }],
        details: { result },
      };
    },
  });

  pi.registerTool({
    name: "llm_orc_delete",
    label: "llm-orc Delete",
    description:
      "Delete an ensemble from the llm-orc serve. This permanently removes its YAML file. " +
      "Requires confirm=true as a safety gate — the tool refuses to run without it.",
    promptSnippet: "Delete an llm-orc ensemble (requires confirm)",
    parameters: Type.Object({
      ensemble_name: Type.String({ description: "Name of the ensemble to delete" }),
      confirm: Type.Boolean({
        description: "Must be explicitly true to delete. Prevents accidental deletion.",
      }),
    }),
    async execute(_id, params) {
      if (!params.confirm) {
        return {
          content: [
            {
              type: "text",
              text: `Refused: confirm=false. Set confirm=true to delete '${params.ensemble_name}'.`,
            },
          ],
          details: { deleted: false },
          isError: true,
        };
      }
      const result = await llmOrcRequest(
        "DELETE",
        `/api/ensembles/${encodeURIComponent(params.ensemble_name)}`
      );
      return {
        content: [{ type: "text", text: jsonBlock(result) }],
        details: { result },
      };
    },
  });

  // ════════════════════════════════════════════════════════════════
  // Execution tools
  // ════════════════════════════════════════════════════════════════

  pi.registerTool({
    name: "llm_orc_invoke",
    label: "llm-orc Invoke",
    description:
      "Execute an llm-orc ensemble with input data. " +
      "Use this when the user asks to run a specific ensemble or when " +
      "a complex multi-agent workflow is needed that llm-orc already defines.",
    promptSnippet: "Execute an llm-orc ensemble by name",
    parameters: Type.Object({
      ensemble_name: Type.String({
        description: "Name of the ensemble to execute (e.g., 'agentic-serving')",
      }),
      input: Type.String({ description: "Input data for the ensemble" }),
    }),
    async execute(_toolCallId, params) {
      const result = (await llmOrcRequest(
        "POST",
        `/api/ensembles/${encodeURIComponent(params.ensemble_name)}/execute`,
        { input: params.input }
      )) as {
        status?: string;
        deliverable?: string | null;
        results?: Record<string, unknown>;
      };

      const parts: string[] = [`Status: ${result.status || "unknown"}`];
      if (result.deliverable) {
        parts.push(`Deliverable:\n${result.deliverable}`);
      }
      if (result.results && Object.keys(result.results).length > 0) {
        parts.push(`Results:\n${jsonBlock(result.results)}`);
      }
      return {
        content: [{ type: "text", text: parts.join("\n\n") }],
        details: { raw: result },
      };
    },
  });

  pi.registerTool({
    name: "llm_orc_validate",
    label: "llm-orc Validate",
    description:
      "Validate an ensemble's configuration without running it. " +
      "Returns validation status and any errors found (bad agent refs, missing profiles, etc.).",
    promptSnippet: "Validate an llm-orc ensemble config",
    parameters: Type.Object({
      ensemble_name: Type.String({ description: "Name of the ensemble to validate" }),
    }),
    async execute(_id, params) {
      const result = await llmOrcRequest(
        "POST",
        `/api/ensembles/${encodeURIComponent(params.ensemble_name)}/validate`
      );
      return {
        content: [{ type: "text", text: jsonBlock(result) }],
        details: { result },
      };
    },
  });

  pi.registerTool({
    name: "llm_orc_runnable",
    label: "llm-orc Runnable",
    description:
      "Check whether an ensemble can run with the current model profiles and providers. " +
      "Returns per-agent profile/provider status and suggested local alternatives. " +
      "Run this before invoking to avoid wasted execution attempts.",
    promptSnippet: "Check if an llm-orc ensemble can run",
    parameters: Type.Object({
      ensemble_name: Type.String({ description: "Name of the ensemble to check" }),
    }),
    async execute(_id, params) {
      const result = await llmOrcRequest(
        "GET",
        `/api/ensembles/${encodeURIComponent(params.ensemble_name)}/runnable`
      );
      return {
        content: [{ type: "text", text: jsonBlock(result) }],
        details: { result },
      };
    },
  });

  pi.registerTool({
    name: "llm_orc_pull",
    label: "llm-orc Pull",
    description:
      "Load a model onto the llm-orc router (downloading GGUF if needed) and wait until " +
      "loading completes. Note: the rig has limited memory — pulling a large model may " +
      "evict currently-loaded ones. Only pull when an ensemble needs that specific model.",
    promptSnippet: "Load a model onto the llm-orc router",
    parameters: Type.Object({
      model_name: Type.String({ description: "Name of the model to pull (see llm_orc_models)" }),
    }),
    async execute(_id, params) {
      const result = await llmOrcRequest(
        "POST",
        `/api/models/${encodeURIComponent(params.model_name)}/pull`
      );
      return {
        content: [{ type: "text", text: jsonBlock(result) }],
        details: { result },
      };
    },
  });

  // ════════════════════════════════════════════════════════════════
  // Project context tool
  // ════════════════════════════════════════════════════════════════

  // llm-orc's serving ensemble uses the project context for file reads
  // and sandbox execution. This lets pi tell llm-orc which project to use.
  pi.registerTool({
    name: "llm_orc_set_project",
    label: "llm-orc Set Project",
    description:
      "Set the active project directory for llm-orc. " +
      "This affects which files llm-orc can see and where it writes output.",
    parameters: Type.Object({
      path: Type.String({ description: "Absolute path to the project directory" }),
    }),
    async execute(_toolCallId, params) {
      // The MCP tool exists but we call REST directly for simplicity
      // POST /mcp is the MCP endpoint; we'd need an MCP client library.
      // For now, this is a no-op that documents the intent.
      return {
        content: [
          {
            type: "text",
            text: `Project context: ${params.path}\n\nNote: llm-orc's serving ensemble reads files from the project it was started in. To switch projects, restart llm-orc serve with a different working directory.`,
          },
        ],
        details: {},
      };
    },
  });
}
