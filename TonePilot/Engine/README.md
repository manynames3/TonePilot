# TonePilot engine — v0.6.3

A Node.js process the Mac app launches for every operation. It is the only component that talks to Lightroom, and the only one that can write.

```text
Mac app ──args──▶ engine.mjs ──TCP (localhost, token)──▶ TonePilot plug-in ──SDK──▶ catalog
   ▲                 │   or, when that plug-in isn't running:
   │                 ├──MCP/stdio──▶ Lightroom bridge 0.24.1 ──TCP──▶ Lightroom MCP plug-in ──SDK──▶ catalog
   └──JSONL events───┤── journal.jsonl (append-only, fsync)  ← single source of truth
                     ├── TonePilotAnalyzer (on-device faces, clipping, EXIF)
                     └── Codex CLI (read-only image assessment, strict JSON schema, no tools)
```

## Modes

| Mode | Lightroom | Lock | Purpose |
|---|---|---|---|
| `doctor [--live]` | health check | no | Offline discovery or a live plug-in handshake. No selection or photo data. |
| `inspect` | read | no | Current selection (IDs, filenames, formats) |
| `compare --session dir` | read | no | Compare current exposure and WB sliders with verified read-back. Skip photos with changed identity or other visible Develop edits. |
| `analyze --ids … --look … --strength … [--resume dir]` | read | yes | Baselines → measurements → scenes → AI → plan |
| `apply --session dir --confirm [--only ids]` | **write** | yes | Reconcile, then write approved edits one photo at a time |
| `restore --session dir --confirm [--only ids]` | **write** | yes | Undo this session's writes where untouched since |
| `reconcile --session dir` | read (+journal) | yes | Settle writes whose outcome was never recorded |
| `sessions`, `show --session dir` | none | no | Views rebuilt from journals |
| `discard --session dir --confirm` | none | yes | Hide a plan that changed nothing |
| `reference --session dir --id …` | read + journal | yes | Keep analyzed settings as scene reference; replan before any apply; `--scene … --clear-reference` resets |
| `select --ids …` | selection only | no (refused while locked) | "Show in Lightroom"; needs TonePilot's plug-in |

## Lightroom setup

The Mac app runs `doctor --live`. Through the bundled MCP bridge it calls the Lightroom plug-in’s `ping` action with empty arguments and requires a boolean `pong: true`. MCP initialization, the desktop bridge version and listening sockets cannot establish that Lightroom answered. The alternative TonePilot plug-in uses its authenticated hello and writable-key response. Neither path asks for the current selection. Use **Read selection** to request it explicitly.

The default Modules folder is a discovery hint. If no health check succeeds, Setup distinguishes an idle installation, an unconfirmed installation and a listener that failed the handshake. Check **File → Plug-in Manager → Lightroom MCP** and start the server, then run **Check again**. A working connection takes priority over local file and process searches. Offline `doctor` alone cannot complete Setup.

Setup also checks that the bridge advertises selection, metadata, preview and Develop operations. Listing them does not exercise them. The [0.27.0 ping](https://github.com/Automaat/lightroom-mcp/blob/v0.27.0/plugin/LightroomMCP.lrplugin/PluginInfoProvider.lua#L195-L203) omits its version, so Setup reports an unknown active version. The pinned Node bridge and an inactive plug-in on disk may have different versions.

**Compatibility limit.** Lightroom MCP 0.24.1 is the previously tested combination. [Plug-in 0.27.0](https://github.com/Automaat/lightroom-mcp/blob/v0.27.0/plugin/LightroomMCP.lrplugin/HandlerMetadata.lua#L263-L301) requires `sections: ["developSettings"]` for metadata to include Develop values. The pinned 0.24.1 bridge rejects this argument. Keep 0.27.0 in place for connection checks. Analysis, write verification and restore depend on those values and remain unsupported with that pairing. See [the fixture evidence](../../docs/EVIDENCE.md#lightroom-mcp-detection-066).

## Modules

| File | Responsibility |
|---|---|
| `engine.mjs` | Mode orchestration, stop handling, preview temp files |
| `journal.mjs` | Append-only fsync'd JSONL; torn-tail tolerant; corruption detection |
| `session.mjs` | Pure fold of journal records → session; **derived** status and safe actions; views |
| `guard.mjs` | Allowlist, slider ranges, per-session and cumulative caps (mired for WB), rounding, read-back classification, WB-aware restore plans, format capabilities |
| `lineage.mjs` | Each photo's pre-TonePilot origin across sessions |
| `lock.mjs` | One mutating engine at a time (PID + process check) |
| `policy.mjs` | Looks and strengths as numbers |
| `scenes.mjs` | Lighting-scene segmentation and reference frames |
| `harmonize.mjs` | Scene-consistent, policy-bounded decisions |
| `assessments.mjs` | Exact-input reuse from existing private journals; explicit scene-reference choices and resets carried only to matching inputs |
| `ai.mjs` | Prompt, strict output schema, Codex subprocess (one photo, or an opt-in batch of one scene's photos), bounded pool |
| `claude.mjs`, `cloud.mjs` | Other assessment providers (`TONEPILOT_AI_PROVIDER`): Claude on Amazon Bedrock or the Anthropic API; TonePilot Cloud (`TONEPILOT_CLOUD_URL`, `TONEPILOT_LICENSE`, backend in `TonePilot/Cloud`) |
| `lightroom.mjs` | Client factory (`connectLightroom`: TonePilot's plug-in if its `bridge.json` exists and it answers, else MCP); MCP client; pinned/bundled bridge; typed errors; apply-time selection interlock (`SelectionGuard`) |
| `tonepilot-bridge.mjs` | Client for TonePilot's own plug-in (`TonePilot/LightroomPlugin`): two localhost ports, newline-delimited JSON, token per request |
| `doctor.mjs` | Diagnostics |
| `Analyzer.swift` | On-device measurements of Lightroom-rendered previews |

## Safety invariants

1. **Analysis never writes.** Only `apply`/`restore` call `set_develop_settings`, only with `--confirm`, only for IDs in the session journal.
2. **Intent before action.** `write-intent` (with the full pre-write state) is fsync'd before the write is sent; `write-result` records what read-back showed. A crash between them leaves the photo `writing`, and the session `interrupted`, until `reconcile` decides from real values.
3. **Never assume a write failed early.** An unconfirmed write is not called "not applied" until `TONEPILOT_SETTLE_MS` (60 s) after it was sent.
4. **Never overwrite the photographer.** Any change to a photo's exposed Develop state between analysis and apply makes it stale (skipped). Restore only touches keys TonePilot wrote and only if they still hold TonePilot's values.
5. **Never claim more than read-back proves.** `verified` = intended values present and nothing else visible changed; otherwise `mismatch` for review.
6. **No compounding.** Caps apply from the photo's origin across all sessions.
7. **Status is derived, never stored.** "Restored" means every photo with a TonePilot change is restored.
8. **Selection interlock without O(n²) reads.** Apply reads the full selection at the start, every 25 photos and before the last; other photos cost one sampled row. A changed selection stops the run within 25 photos, usually sooner. Per-photo identity and staleness checks — not the interlock — are what keep writes on the right photos.

Limits of the bridges: the MCP bridge exposes ~25 Develop fields, so masks, crop, profile, lens and calibration cannot be checked through it. TonePilot's plug-in also reports every scalar Develop value (`developSettings.full`), which staleness and read-back checks compare whenever both snapshots have it; non-scalar settings such as mask geometry are still not compared. TonePilot never sends any of them.

With TonePilot's plug-in, `apply` asks Lightroom for a Develop snapshot named "TonePilot before <session suffix>" right before each photo's first write in a session (journaled as `photo-snapshot`). It is best effort: an unsupported or failed snapshot never blocks the write.

## Journal records

`session-created`, `photo-baseline`, `photo-unsupported`, `photo-measured`, `scenes`, `photo-assessed`, `photo-proposed`, `plan-revision-started`, `scene-reference`, `plan-ready`, `analysis-failed`, `analysis-resumed`, `apply-started`, `photo-stale`, `photo-snapshot`, `write-intent`, `write-result`, `post-check`, `apply-finished`, `restore-started`, `restore-conflict`, `restore-intent`, `restore-result`, `restore-finished`, `session-error`, `discarded`. Unknown types are ignored (forward compatible).

Photo states: `pending → baselined → proposed | skipped | flagged | unsupported → (stale) | writing → applied | apply-mismatch | apply-failed → restoring → restored | restore-mismatch`.

## Decision pipeline

1. **Measure** both cheek patches when each has enough usable pixels. Fall back to the central face region if either fails. Equally prominent faces share weight in exposure stops. Check highlight headroom, scene colour and EXIF locally.
2. **Group scenes** in capture order. Hard splits: camera body, flash on/off, > 30 min. Soft cues (scored): > 5 min, metered light change, as-shot WB change, surroundings — the last only counts fully once time has passed.
3. **Assess** with the model: illuminant, mixed light, backlight, intent, skin cast, subject exposure, proposed values, confidence — strict JSON.
4. **Decide** per scene: gate by confidence and intent; exposure target = median of the agreeing frames' implied face brightness; WB = scene median in mired, or AWB-drift sync; tone = own proposal blended with the scene median, plus the look's bias; every value scaled by strength, dead-banded, clip-guarded, clamped from origin, then re-validated by `guard.mjs`.

## Environment

`TONEPILOT_RUNS_DIR`, `TONEPILOT_CODEX`, `TONEPILOT_ANALYZER`, `TONEPILOT_MCP_SERVER` (bundled bridge), `TONEPILOT_PARENT_PID`, `TONEPILOT_SETTLE_MS`, `TONEPILOT_AI_CONCURRENCY` (1–4, default 2), `TONEPILOT_AI_BATCH` (photos per model call, 1–6, default 1; see EVIDENCE.md), `TONEPILOT_WRITE_TIMEOUT_MS`, `TONEPILOT_SELECTION_FULL_EVERY` (default 25), `TONEPILOT_BRIDGE_FILE` (default `~/Library/Application Support/TonePilot/bridge.json`). Tests also use `TONEPILOT_NPX` / `TONEPILOT_MCP_ARGS` to substitute the mock MCP bridge and point `TONEPILOT_BRIDGE_FILE` at the mock plug-in (or at nothing).

## Consistency and result checks

Single-photo analysis reuses a successful assessment only for identical observed photo settings, preview, measurements, scene context, prompt/schema, engine version and provider/model. `--fresh-assessment` makes a fresh call; batched assessments are always fresh. Old journals without reuse keys, discarded/incomplete/damaged sessions, and changed inputs are excluded. Reuse stats name the source session and record zero new tokens/time. Provider comparisons request fresh assessments; repeatability scoring rejects reused judgments.

An approved scene reference is journaled before replanning and keeps its analyzed settings. Exposure requires a reliable face on the reference; RAW WB guides only frames without their own skin correction. Changed reference identity/settings are refused before approval and dependent writes. A plan revision cannot be applied until complete, and cannot start after an apply attempt. Explicit reference timestamps, including resets in older sessions, govern exact-matching future passes.

People and clothing supply the highlight check when the measurement covers every face. Other frames use the whole preview. The planner checks the rounded 0.01 EV adjustment against the interpolated curve. After apply, the engine retries unchanged previews at the original request size. The scene comparison checks the number, sampling method and overlap of dominant faces when available. The RAW skin warning checks for a large colour change opposite the planned WB direction on comparable cheeks. The projection uses an approximate neutral response and compensates for brightness. The warning never triggers another write.
