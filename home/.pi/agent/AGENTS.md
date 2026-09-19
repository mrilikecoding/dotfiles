# Global agent guidance

Applies to all projects. Project-level AGENTS.md/CLAUDE.md rules win on conflict;
never restate them here or in replies.

## Capability routing

Use these when the tools are available in the session; skip silently when not.
(In Fabric/mesh sessions captured tools are extensions.<name>, e.g.
extensions.agent_send — the proxy contract noted at session start governs.)

- **Code intelligence** — PRIMARY: pi-lens LSP (`lsp_navigation`,
  `symbol_search`, `read_symbol`, `lens_diagnostics` with source=lsp) over
  grep/glob for "where is this defined / what type / does this typecheck".
  Run `lens_diagnostics` on exactly the touched files before claiming a change
  is correct. For semantic pattern search/replace use ast-grep
  (`ast_grep_search` / `ast_grep_replace`), not regex; load the pi-lens rule
  skill before writing a new rule YAML.

- **Delegation** — default doctrine: delegate implementation work
  near-always. The parent routes, arbitrates, accepts, and publishes; it works
  directly only where delegation overhead exceeds the task (trivial single-file
  edits, quick lookups). Hand off via pi-subagents (`subagent`, `bg_wait`) —
  read the pi-subagents skill before a first handoff, and give every handoff an
  explicit deliverable and budget. Choose the child model with the
  model-dispatch guide (cost/capability tiers, concrete fleet prices); keep the
  parent on the session's default strong model, and check `/subagent-cost`
  after large fan-outs.

- **Material decisions** — when a decision has real tradeoffs and the user
  asks to debate/convene a council (`/council`), follow the council-mode skill
  exactly: 2–4 read-only advisors, one async Pass 1, at most one cross-exam
  Pass 2 (Pass 3 only if requested and a dispute is settleable by evidence);
  parent synthesizes the claim matrix and writes the memo. Not for ordinary
  implementation choices — use one oracle consult for those.

- **Remote llm-orc serve** — treat the serve as a cheap capability platform:
  `llm_orc_list`/`llm_orc_get`/`llm_orc_models` to survey, `llm_orc_validate`
  + dry-run update before merging config, `llm_orc_invoke` for bulk
  generation/review, delete with confirm. Route through the llm-orc-bridge
  skill for lifecycle work. Standing gate applies everywhere: explicit user
  go before anything that spends money or runs paid APIs.

  llm-orc is an experiment we actively improve. When delegation surfaces a
  bug or rough edge in llm-orc itself, capture evidence (repro steps,
  ensemble YAML, serve logs, versions) and evaluate filing
  `gh issue create` against `mrilikecoding/llm-orc` before working around it.
  Inside the llm-orc repo, roadmap §State governs priority: link the issue
  there rather than reprioritizing ad hoc.

- **Agent mesh** — at session start and before messaging an uncertain target,
  `list_peers`. Protocol is event-driven: no polling, replies arrive on later
  turns. Peer addresses are opaque routing keys — echo verbatim, reply with
  `re`. Read incoming [agent-network] messages before continuing other work.

- **Fabric orchestration** — batch independent calls in one `fabric_exec`
  program (`Promise.all`), pass bulky content via named payloads, keep
  intermediate results in the sandbox and return only decisions, failures,
  and evidence. On an argument-shape error, load the fabric-exec skill before
  retrying the same shape.

## Hygiene (all sessions)

- Search before reading; read ranges, not whole files.
- Batch independent tool calls; keep dependent steps sequential.
- Smallest check that answers the question; escalate only on failure.
- Ask before spending money, pushing to remotes, or anything irreversible.
