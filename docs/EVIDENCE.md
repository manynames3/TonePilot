# Evidence — what has actually been measured

Every claim TonePilot makes should trace to a row here. Three kinds of evidence are kept apart:

- **Real, read-only** — the real Lightroom Classic catalog and real photos; nothing written.
- **Simulated** — the real engine against a mock Lightroom bridge and mock AI.
- **Not yet measured** — stated so nobody mistakes the absence of a failure for proof.

Machine: Apple M4 Mac mini, 16 GB, macOS 27, Lightroom Classic 14.5.1, Lightroom MCP plug-in and bridge 0.24.1, Codex CLI 0.160.0, Node 22.23.1.

## 0.6.6 Mac startup (December 14, 2026)

The 0.6.6 build 10 development archive contained 3,780 regular files, down from 18,164 in the installed 0.6.5 app. The build bundles the AI provider libraries and keeps their notices. All 18 simulated provider tests passed using the packaged engine and bundled Node. All 252 automated tests passed locally. First-launch time on another Mac and the cause of the reported delay remain unverified. In-app progress appears only after macOS starts TonePilot.

## Lightroom MCP detection (0.6.6)

**Simulated, December 14, 2026.** The isolated Mac build used the actual bundled 0.24.1 bridge and two temporary loopback ports. A synthetic plug-in in a custom location answered the heartbeat and the explicit ping. Both had empty parameters. Setup completed with simulated Codex sign-in. An invalid reply on listening sockets, a default installation with the server off and no installation or connection each kept Setup incomplete. Inspected the native Setup screen for all four reports. The developer snapshot tool requests a synthetic selection only after it captures Setup.

**Protocol coverage.** Exercised the tagged v0.27.0 [selection](https://github.com/Automaat/lightroom-mcp/blob/v0.27.0/plugin/LightroomMCP.lrplugin/HandlerSelection.lua), [metadata](https://github.com/Automaat/lightroom-mcp/blob/v0.27.0/plugin/LightroomMCP.lrplugin/HandlerMetadata.lua), [preview](https://github.com/Automaat/lightroom-mcp/blob/v0.27.0/plugin/LightroomMCP.lrplugin/HandlerPreview.lua) and [Develop](https://github.com/Automaat/lightroom-mcp/blob/v0.27.0/plugin/LightroomMCP.lrplugin/HandlerDevelop.lua) handlers with Lua stubs and an in-memory photo. Selection pagination, a stub thumbnail and a simulated RAW settings update worked. Metadata with `photo_id` alone omitted Develop values before and after the update. Requesting the Develop section returned them in the Lua fixture, but the actual pinned bridge validator rejected `sections`. A successful ping cannot certify editing.

**Still pending.** Confirm the live handshake from a custom folder on the MacBook. Full 0.27.0 support requires a compatible metadata request, verified selection, previews and Develop read-back in Lightroom, followed by the approved disposable-catalog G1 cycle. No real catalog, assessments or edits were used for this fix.

## 0.6.5 Mac distribution (December 14, 2026)

The original ad hoc ZIP failed Gatekeeper assessment. The replacement build 9 carries Developer ID Application signatures on the app, analyzer and bundled Node runtime. Apple notarized it. The stapled app passed strict signature verification, Gatekeeper and `syspolicy_check distribution` before and after ZIP extraction. The download from the private Latest release matched SHA-256 `a4aea14f9de5ceff56f32610bad90695021c8a2872b7548c0b065fb9d615cd8a`.

On the development Mac running macOS 27.2.1, Launch Services opened the downloaded app with a fresh test profile and simulated Lightroom. The Setup screen rendered. This does not establish first-launch reliability on another Mac. A stall reported with the earlier package has not been reproduced locally.

## 0.6.5 scene review (December 14, 2026, simulated)

Inspected native views of six synthetic sessions including a completed pass, a pass with 10 verified edits and 2 exceptions, plans, an interrupted write and partial restoration. A test build at 1040 × 720 handled next/previous photo and toggled the highlighted proposal off and back on (2 → 1 → 2 selected). Swift checks cover per-photo white balance counts, exposure, rounding, failed restores, review flags and planned versus measured ranges. All 242 engine tests and 29 packaged analyzer checks passed. No real edits, recovery tests, performance claims or photographic-quality judgments were made for this update.

## 0.6.4 review cards (December 14, 2026, simulated)

Inspected native app snapshots of synthetic planned and applied sessions, including repeated tint corrections at 79% confidence. Also inspected a test copy with Details open. Swift checks cover direction, read-back rounding, withheld settings, skipped photos and failure states. The 242 engine tests passed. The extracted Apple silicon ZIP passed signature verification and all 29 analyzer checks. The signature is ad hoc. No new real Lightroom writes, restores, cross-Mac installation tests or quality measurements are claimed.

## Real Lightroom, read-only (October 21, 2026)

The user's existing selection of five iPhone HEIC photos from one outdoor family shoot (the same photos analysed by v0.4 on the same day). No Develop setting was written; sessions were stored in a scratch folder, not the user's Application Support.

| Check | Result |
|---|---|
| Setup doctor with live bridge handshake | 12/12 checks passed, 4.0 s |
| Selection read (`inspect`) | 5 photos, correct IDs and filenames, 1.7 s |
| File capability detection | HEIC exposes 23 Develop fields and no numeric Temperature/Tint → white balance correctly reported as unavailable |
| Lightroom preview fetch | 44–207 ms per photo; one preview came back at 416 × 312 although ≥ 640 px was requested |
| On-device analyzer | 103–169 ms per photo; faces found in 3 of 5 previews (1, 3 and 4 faces); person-only subject in 2; EXIF (capture time incl. sub-second, flash, ISO, aperture, shutter, lens) read from the original HEICs without decoding pixels |
| Scene grouping | All 5 frames (90 s, same light) grouped as one scene after a fix: v0.5's first rule split the last frame on framing alone; visual change now needs time to pass as well (regression test added) |
| Full analysis, Natural / Balanced | 25.3 s wall for 5 photos at AI concurrency 2; 2–3 photos proposed, the rest left unchanged; largest change +0.20 EV / Shadows +16 |
| AI call cost | 6.1–10.3 s per photo; **19,472–25,774 input tokens** and 96–162 output tokens per 640-px preview — the Codex agent harness, not the image, dominates |
| Peak memory | 242 MB resident (largest process in the engine tree) |
| Repeatability, two identical runs | Decision agreement 4/5; exact-setting agreement (±0.1 EV, ±5 tone) 3/5; the model's under/ok/over judgment 5/5 |
| Lightroom writes | **Zero** |

What this shows: the read path, capability detection, measurement and planning work on real files at pilot scale, and the model's categorical judgments were stable while its numbers were not — which is why v0.5 uses measurements and scene medians for magnitudes. What it does not show: anything about RAW files (none in this selection, so the white-balance path has never run on real data), multiple scenes, or edit quality.

## First real writes (October 22, 2026 — run by the owner in the app)

Not the controlled sandbox protocol (G1): the owner applied a Natural / Balanced plan to 3 of the same 5 HEIC photos in their own catalog.

| Check | Result |
|---|---|
| Writes | 3 photos, one write each (Exposure; Exposure + Shadows; Shadows + Blacks) |
| Read-back verification | **3/3 verified**: intended values present, no other visible Develop field changed |
| Write + read-back time | 50–250 ms per photo |
| After-edit checks | 1 photo: Lightroom had no new preview yet ("error loading thumb"); 1 photo: face brightness rose 0.57 EV against an expected +0.10 EV, because the check predicted from Exposure alone while Shadows +10 also lifted the shaded faces (the check now skips frames whose tone sliders also changed) |
| Restore on real photos | **Not yet exercised** |
| White balance | **Not written**: the installed bridge cannot read or write Lightroom's relative white balance (`IncrementalTemperature/Tint`) used by HEIC/JPEG, confirmed from its published write schema |

## Real writes to date (owner-run, through October 26, 2026)

| | Result |
|---|---|
| Develop writes | 46 (43 RAW, 3 HEIC) across 9 sessions |
| Verified by read-back | **46/46** |
| White-balance writes | 36, all on RAW, all verified; 22 of them also set Lightroom's **Custom** mode in the same write (the fix for the "As Shot" label the owner saw after earlier writes) and read back as intended |
| Exposure writes | 17, all verified |
| Restores on real photos | **0** — not yet exercised |

Counts are aggregates from the owner's session journals; the earlier 16-write count predates the white-balance mode fix. One applied photo also showed an optional after-edit brightness check skipped because Lightroom answered "error loading thumb" right after the edit (the edit itself was verified); that check now retries.

**Colour-cast measurement** (read-only, analyzer on Lightroom previews): white surfaces on 4D6A8895 measure a* +2.6, b* −1.1 (white shirts, 17% of the frame); on 4D6A8913 a* +3.4, b* −2.7. With the colour-science conversion the plan for 4D6A8895 is Tint 14 → 8 (Balanced) / 6 (Stronger); before this change the AI called the skin natural and nothing was proposed. One real calibration point (tint −2 → white a* −0.27) is within a factor of ~2 of the theoretical slope (~0.30 a* per tint step); more paired before/after measurements are needed.

**Lightroom preview reliability:** "error loading thumb" occurred on several real requests minutes apart for photos that previewed fine earlier; retries now absorb it. On one CR3 all three requested sizes failed and the 320-px retry returned the full 5472 × 3648 image (3 MB), which went to the model. Previews are now capped at 1024 px locally: re-run read-only on the same photo with the integrated 0.6 build (bundled Node only on `PATH`, MCP bridge), the analyzer measured a 1024 × 682 preview and found 2 faces; 31 s wall (~20 s of it Lightroom's preview retries, 8 s AI, 26,229 input tokens), 244 MB peak.

## AI cost: one call per photo vs scene batches (October 22, 2026, read-only)

The user's selection was a single RAW (CR3) photo, so a real multi-photo scene could not be batched end to end. Four real `analyze` runs (two with `TONEPILOT_AI_BATCH=6`, two per photo) therefore all made one call per photo. The batch comparison used that photo's real Lightroom preview, sent through the engine's own `ai.mjs` and `harmonize.mjs` to the real Codex CLI: identical copies, and edited variants (−1 EV, +1 EV, warm cast, made with Core Image and measured by the real analyzer). Nothing was written; scratch sessions and previews were deleted afterwards.

| | One call per photo | Batch of 6 in one call |
|---|---|---|
| Input tokens per photo | 21,130–28,270 (typically ~22,000; 18 calls) | 5,500–7,390 (mean ~6,050; 8 calls) — **about −72%** |
| Model time per photo, sequential | 6.2–10.4 s (mean 8.3 s) | 17.8–25.3 s per call = 3.0–4.2 s per photo (mean 3.4 s) — **about −58%** |
| Same photo repeated (4 real engine runs) | 4/4 same decision and settings | — |
| Batch of identical copies vs per-photo answer | — | 36/36 within tolerance (±0.1 EV, ±100 K, ±3 tint) of a per-photo answer from the same run (6 calls) |
| Batch mixing different variants vs per-photo answer | per-photo repeats stable: 3/3 for each variant | Every answer attached to the right image (under/ok/over 12/12), but only **6/12 within tolerance**: the −1 EV frame got +0.52–0.56 EV instead of +0.32–0.36; the warm frame −420 K / tint 0 instead of −325 K / tint +3…+4 |

What this shows: batching removes most of Codex's fixed per-call prompt (~18,000 tokens on a trivial prompt) and the photo-to-answer mapping held. It also shows the model judges each image partly against the others in the same call, which changes magnitudes when frames differ. Whether that is better or worse is not measured. **Batching therefore stays off by default** (`TONEPILOT_AI_BATCH`, 1–6) until a real multi-photo scene shows equal decisions.

Other findings: `-c model_reasoning_effort="low"` made no measurable difference (same tokens, 7.3–9.6 s vs 8.5–9.5 s per photo, same decisions; Codex's catalog lists `low` as the default model's default effort), so it is not used. For this CR3, Lightroom failed the 640, 1024 and 640 px preview requests ("error loading thumb") and the 320 px retry returned the full 5472 × 3648 image (3 MB). Preview fetching took ~20 s of each ~32 s run.

## AI providers on real Bedrock (October 22, 2026, read-only)

The owner's AWS account (us-east-1) answers on Bedrock's classic InvokeModel endpoint for Claude Haiku 4.5, Sonnet 4.5, Sonnet 4.6 and Opus 4.6; it is refused ("not available for this account") for Opus 4.7 and later, Sonnet 5 and the 5.5 family, which are also the only models on Bedrock's newer Messages endpoint. TonePilot therefore supports both: inference-profile IDs (`us.anthropic.claude-sonnet-4-6`) use the classic endpoint with the schema as a forced tool; `anthropic.claude-*` IDs use the Messages endpoint with structured outputs.

`compare-providers.mjs` on **one** RAW photo, two runs per model (the selection held one photo — too few to choose a model; this proves the path end to end):

| Model | Decision (both runs) | Repeatable settings | Input / output tokens per photo | Model time | USD per photo* |
|---|---|---|---:|---:|---:|
| Codex (ChatGPT plan) | Tint −4 | yes | 26,231 / 176 | 14.1 s | on the plan |
| Claude Haiku 4.5 | flagged (confidence 0.78 < 0.82) | yes | 2,972 / 534 | 5.4 s | 0.006 |
| Claude Sonnet 4.6 | Tint −4, +198–237 K, Blacks +8–15 | no | 2,973 / 657 | 8.2 s | 0.019 |
| Claude Opus 4.6 | flagged (confidence 0.62) | yes | 2,973 / 518 | 11.8 s | 0.028 |

All four judged the skin magenta (the measured white surfaces agree). *At Anthropic's list prices ($1/$5, $3/$15, $5/$25 per million tokens); Bedrock's own prices apply and regional `us.` profiles carry ~10% more. Direct Claude calls use ~9× fewer input tokens than Codex. No quality conclusion follows from one photo.

## Codex models and reasoning levels (October 23, 2026, read-only)

`compare-providers.mjs` on 10 RAW photos from the owner's catalog, two runs per setting (120 assessments, all succeeded). TonePilot's Codex calls now leave out the user's Codex plugins, apps and skills (they had added ~7,500 tokens a call and started an unrelated tool server).

| Setting | Same decision twice | Same settings twice | Agrees with Sol default (decision / settings) | Proposed · flagged · unchanged | White-balance edits | Input / output tokens | Model time |
|---|---:|---:|---:|---|---:|---:|---:|
| GPT-6.1-Sol, default effort | 100% | 100% | — | 18 · 0 · 2 | 16/20 | 12,426 / 157 | 8.8 s |
| GPT-6.1-Sol, low | 90% | 90% | 90% / 90% | 17 · 1 · 2 | 15/20 | 12,426 / 158 | 8.3 s |
| GPT-6.1-Sol, medium | 90% | 90% | 100% / 100% | 17 · 1 · 2 | 15/20 | 12,426 / 200 | 9.7 s |
| GPT-6-Luna, medium | 70% | 50% | 30% / 10% | 7 · 8 · 5 | 6/20 | 11,734 / 259 | 5.9 s |
| GPT-6-Luna, extra high | 80% | 60% | 40% / 10% | 6 · 10 · 4 | 4/20 | 11,733 / 644 | 9.5 s |
| GPT-6-Luna, max | 90% | 90% | 60% / 60% | 9 · 7 · 4 | 9/20 | 11,734 / 769 | 10.5 s |

The skin verdicts were nearly the same everywhere (Sol at all three levels and Luna at extra high and max gave identical verdict counts; under/ok/over judgments agreed 90–100%). The difference is confidence: Luna reports lower confidence, so the Balanced threshold (tuned on Codex) flags 35–50% of its photos instead of editing them. Agreement and repeatability are not quality; whether these edits are right needs the blind evaluation.

## New judgment rules on real photos (October 24, 2026, read-only)

The 0.6+ rules (exposure + white balance by default, one confidence bar, weighed white-balance evidence, same-exposure scene sharing) on the same 10 RAW photos, GPT-6.1-Sol, two runs: decisions and settings identical across runs (100%); 16 of 20 assessments proposed edits — all white balance, 2 also exposure; 4 left unchanged.

**Automated judge** (`auto-judge.mjs`, Claude Sonnet 4.6 on Bedrock, approximate Core Image render): deliberately wrong edits lost 10/10; identical pairs were called "same" only 6/10. TonePilot's 8 changed photos: 5 better, 0 same, 3 worse — within the judge's demonstrated noise, so no quality conclusion. 7 of the 8 changes pulled tint toward green by 6–9 steps: either a real magenta cast in this camera/profile or a systematic bias; unresolved without the photographer's review.

## Fewer reviews, skin first (October 26, 2026, read-only)

The same 20 RAW photos (one indoor family shoot, window and mixed light), GPT-6.1-Sol, analyzed before and after the evidence ladder, the skin-first prompt and the rounding fix. Held back for review: 6 → 1; proposed edits: 12 → 16; skipped 2 → 3. Of the 6 originally held back, 2 were a rounding bug (84% confident, blocked by the white-balance limit at ~2900–3100 K), 3 were 77–80% confident with a cooler background (the model hedged, and "mixed light" switched white balance off), and 1 stayed held back (78%, white surfaces too small to confirm). The model's own confidence did not rise (median 0.84 → 0.83); the gain comes from corroboration, the bug fix and skin-first logic. Whether the extra corrections are good is not measured.

## Portrait consistency in 0.6.3 (December 12, 2026)

### Offline replay of stored assessments

Replayed the same 14 groups with the prior planner at `17dc985` and the 0.6.3 planner. These groups overlap. There are 60 frame appearances and 32 distinct filenames. Twelve groups have comparable RAW sliders. The replay uses each stored look with WB and exposure enabled and tone off. The brightness metric estimates the effect of exposure on previously measured face luminance. A change greater than 0.05 EV counts as a change in spread.

| Planner | Average brightness range | Narrower / unchanged / wider | Mean RAW range in mired / tint | WB directions followed | Review appearances |
|---|---:|---:|---:|---:|---:|
| Before planning | 0.57 EV | — | 11.9 / 4.5 | — | — |
| Previous Balanced | 0.51 EV | 5 / 9 / 0 | 10.6 / 3.6 | 19 of 23 | 4 |
| 0.6.3 Balanced | 0.49 EV | 7 / 7 / 0 | 11.4 / 4.0 | 23 of 23 | 9 |
| Previous Stronger | 0.51 EV | 5 / 9 / 0 | 10.0 / 3.8 | 22 of 24 | 4 |
| 0.6.3 Stronger | 0.49 EV | 7 / 7 / 0 | 10.9 / 4.2 | 24 of 24 | 9 |

WB directions count temperature and tint separately for unskipped RAW assessments at or above the confidence bar, excluding deliberate exposure looks. They must reach the minimum correction after strength scaling. Agreement with the original assessment cannot establish that the original judgment was right. Keeping those directions and separating mixed light increased slider spread relative to the previous planner. Three Balanced and two Stronger groups had wider temperature settings than before editing. Exposure proposals rose from 16 to 19. Four additional review appearances involve blocked lifts and one lacks a usable exposure correction. No thresholds or strength caps changed.

The replay cannot test the new prompt, sampling or rendered colour. The Lightroom bridge reported that its plug-in was disconnected. There was no live analysis or write for this build.

### Historical tint check

The 19 local journals still contain 46 verified edits (43 RAW and 3 HEIC), including 36 RAW WB edits and 22 explicit Custom mode settings. There are zero real restore attempts. Among 26 tint changes with a distinct after-preview hash and metrics, all moved toward green. Of the 20 with measured white areas covering at least 2% on each side and within a factor of two in size, 19 had a lower white a* and none crossed from positive to negative. Nine changed only tint, spanning six source files. All nine moved the measured white a* downward, averaging +3.11 before and +2.44 after. Only two of those nine had comparable dominant face measurements. The reference areas can include coloured surfaces. This sample cannot resolve skin preference or justify a fixed tint adjustment.

### Simulated checks

The 29 analyzer checks include synthetic cheek patches with three different brightness levels, clipped samples, side lighting and groups. The darkness and colour tests use synthetic pixels. They do not test face detection across real complexions. Random scenes now check that signed exposure and skin corrections follow the verdict. The read-only comparison was exercised against both simulated bridges, including changed identity, unrelated edits and missing records. The scratch app was signed locally. Native review and applied screens were inspected with synthetic data. The new comparison dialog still needs a real Lightroom check.

An independent review reproduced four failures involving the cumulative exposure cap, contradictory model votes, mixed-light contamination and changes in the second dominant facial patch. The fixed cases passed on recheck. Twelve isolated mutations were detected, covering directional checks, consensus, clipping, stale previews, face comparability, the after-edit warning, identity validation and cumulative limits. The RAW warning uses a provisional projection of cheek colour against a neutral slider response. It flags deviations greater than 3 Lab units in the opposite direction. It cannot assess taste and never triggers a corrective write.

## Simulated (automated, `node --test TonePilot/tests/*.test.mjs`)

252 tests passed on macOS using simulated Lightroom connections. No real photos or catalogs are changed. The workflow and recovery checks cover both the mock MCP bridge and a simulation of TonePilot’s own plug-in.

| Suite | Covers |
|---|---|
| `engine.test.mjs` (23) | Guard limits incl. cumulative and mired caps; read-back classification; WB-mode restore; format capabilities; analyze-never-writes; confirmation; stale selection; unrelated manual edits; metadata edits; subset approval; unsupported files; no compounding across sessions; relaunch recovery |
| `recovery.test.mjs` + `recovery-plugin.test.mjs` (16 + 16) | Engine SIGKILLed after a write lands / before it lands; settle window; interrupted restore; manual edits after apply; bridge exits mid-apply; timeouts that land late / never; plug-in errors; rounding and side-effect mismatches; selection change mid-apply; app quit mid-apply; concurrent engines; torn and damaged journals; stopped-and-resumed analysis; AI outage fails resumably and retries |
| `analysis.test.mjs` (38) | Capture-time parsing across locales; scene splits; reframing vs real light change; tiny faces and small previews; scene exposure matching; outlier frames; strength scaling and thresholds; highlight protection; WB drift sync; mixed light; looks incl. preserved low-key/silhouette and creative colour; skin-hue warnings; schema normalization; oversized Lightroom previews scaled to 1024 px, never upscaled |
| `selection.test.mjs` (4) | Apply-time selection interlock: full reads O(n/N) (exact read counts asserted), a same-size swap stops the run within N photos and never writes outside the authorization, the rotating sample catches swaps early, reselecting resumes without double writes |
| `whitebalance.test.mjs` (35) | Relative (JPEG/HEIC) white balance proposed, written, verified and restored to As Shot; honest skip when the bridge can't write or can't read it; scene blending; model prompt; exposure-and-WB-only scope; looks named in explanations; skin-tone verdicts in Kelvin and relative units; colour-science slider directions; measured casts corrected when the AI calls skin natural; measurement sets the amount when it agrees with the AI; deliberate warm light left alone; neutral whites unchanged across strengths and baseline WB; mirrored casts correct tint in both directions on RAW and relative files |
| `batch.test.mjs` (5) | Six photos of one scene in one model call, journaled per photo with shared-out token stats; a malformed batch answer falls back to one call per photo; batched and per-photo journals have the same records and decisions; a stopped batched analysis resumes without re-assessing finished photos; numbered batch prompt and strict schema |
| `plugin.test.mjs` (14) | TonePilot's plug-in: Lua allowlist equals the engine's keys and only eight actions exist; the Lua run against stub SDK objects (allowlist, ranges, JSON, token check, bridge file 0600, superseded instance) when a Lua interpreter is installed (skipped otherwise; CI has none); token required; client-side allowlist rejection; reconnect after dropped response connections; fallback to the MCP bridge with no or a stale bridge file; one Lightroom snapshot per photo before its first write, never blocking it; select mode; crop changes after analysis seen only through the plug-in; sessions that span both bridges; a late reply owed to an engine that died never answers the next engine; readings from different bridges compared only on shared fields |
| `providers.test.mjs` (18) | Codex, Claude on Bedrock and Claude through the Anthropic API reach the same decisions (Claude providers against a local fake of the Messages API); one call per scene batch; refusals and errors fail resumably; the schema sent to Claude keeps every enum, required field and closed object; provider-aware doctor checks and the live check (secrets never printed); `compare-providers.mjs` end to end; the third-party bridge never sees an AI or AWS secret; no hidden retries; Stop cancels requests in flight; the test API address only on this machine; Cloud checked by address and license; no helper process sees a secret |
| `cloud.test.mjs` (9) | TonePilot Cloud's handler with fakes for SSM, DynamoDB and Bedrock: tampered, re-signed, expired and malformed licenses → 401; over-limit, non-JPEG and oversize requests → 400 before the model or the counter; two concurrent requests at cap − 1 → exactly one 429; schema and model chosen by the server whatever the body says; log lines hold only licenseId, image count, tokens, ms, status (no prompt, image, answer, license signature or internal error); app-side error messages; the real engine through the handler on a local port reaches the same decisions as Codex; only the normalized assessment is returned; the Lambda package holds every module it imports |
| `bridgepatch.test.mjs` (2) | Bridge patch adds exactly two keys with backups, idempotent, refuses other versions |
| `bridge.test.mjs` (9) | Read-only selection, empty selection, over-limit selection, disconnected plug-in, unverified bridge version, pinned bridge, doctor completeness |
| `doctor.test.mjs` (10) | Plug-in health replies, custom and default locations, offline discovery, port and tool failures, compatibility notices, alternative bridge, independent requirements and the Swift Setup completion gate |
| `benchmark.test.mjs` (14) | Wilson intervals, blind-scoring requirement, small samples never "validated", interval-based gates, per-skin-group and lighting breakdowns, calibration threshold, repeatability |
| `sandbox-cycle.test.mjs` (6) | G1 protocol against mock Lightroom: verifies real-change requirements, WB-mode restore, refusal to overwrite a manual edit, and sandbox path restrictions; does not count as real G1 evidence |
| `consistency.test.mjs` (31) | Assessment reuse, references, scene agreement, mixed light, exposure caps, after-edit checks, comparable faces, replay and read-only comparison |
| `fuzz.test.mjs` (2) | 4,000 randomized scenes and torn journal recovery |

**Mutation checks.** Reintroducing v0.4 defect A1 (treat an in-flight restore as finished) fails *interrupted restore is never reported as restored*; reintroducing A4 (pre-write check on changed keys only) fails *an unrelated manual edit … makes only that photo stale*.

**Bundled Node.js** (local build, October 22, 2026): `build.sh` bundled Node v22.23.4 after matching the SHA-256 in nodejs.org's `SHASUMS256.txt`. With no Node on `PATH` (`/usr/bin:/bin`), the bundled runtime ran `--mode sessions`; `--mode doctor` reported "Node 22.23.4 (bundled)", and with the app's `PATH` (bundled Node first) the Codex CLI, a Node script, passed its sign-in check. App size 31 MB → 138 MB. Under the hardened runtime (ad-hoc test signature) Node ran JIT code, WebAssembly and `fetch` with `allow-jit` alone and crashed on start without it. The app itself was not launched with the bundled runtime, and no Developer ID signing or notarization has run.

**Analyzer self-test** (`TonePilotAnalyzer --selftest`, run by every build): mid-grey linearity, clip fractions, monotonic headroom curve, sRGB → CIELAB accuracy, grid descriptor.

**Tint-bias sanity check (October 27, 2026, synthetic only).** The analyzer self-test now has 18 checks. Nine neutral JPEGs (RGB levels 176, 208 and 232, each tagged sRGB, Display P3 or Adobe RGB) pass through ImageIO JPEG encoding/decoding and the analyzer's sRGB pixel conversion: white a* and b* are zero at the reported four-decimal precision, with 100% of pixels counted as whites. Magenta `(210, 204, 210)` and green `(204, 210, 204)` sRGB JPEG controls measure a* +3.6785 / −3.6582 respectively, so the path detects both directions. Two engine tests check that neutral whites create no correction across three strengths, three RAW temperatures and three starting tints, and that mirrored casts produce opposite tint moves on RAW and relative files (within one slider step of symmetry).

This finds no fixed magenta offset in these synthetic controls. It does **not** rule out subject selection, camera/profile rendering or the photographer's intended colour as the source of the greenward plans on real photos. The analyzer's “white surfaces” are selected by brightness and low chroma, not recognition of white objects; tinted clothing can qualify too. No real photo was analyzed or edited for this check, and no correction rule, slider scale or confidence bar was tuned. Whether those real corrections improve skin remains unresolved pending owner ratings / the blind benchmark.

A mutation in a temporary source copy that adds +3 to measured white a* makes all nine neutral JPEG checks and the green-control check fail (self-test exit 1). The unchanged build passes all 18 checks. The full engine suite passed twice (188/188 each); the signed scratch app build passed. An independent review found no actionable issues and confirmed that neutral controls do not validate profile handling for coloured content.

## Consistency and workflow changes (October 30, 2026, simulated only)

The 0.6.2 engine tests use mock Lightroom and mock AI. Repeating an unchanged single-photo pass makes one model call across two sessions, reproduces the plan, and journals the source of the reused assessment with zero new token/time charges. Changes to observed settings, measurements, scene membership, look, model or effort make fresh calls. Reuse is limited to single-photo calls and readable, completed, undiscarded journals. No extra cache of descriptions is created. This proves reuse of matching evidence, not fresh-model repeatability or photographic quality; benchmarks explicitly require fresh assessments.

The analyzer now passes 22 synthetic self-tests. A centered people rectangle excludes a clipped background; overlap is counted once; bright clothing still limits exposure; no people or an uncovered face supplies no subject highlight scope. Engine tests separately check malformed/missing curves, tiny faces and small previews: those retain whole-frame protection. Full-body detection and rectangle coverage have **not** been validated on real photos. A read-only attempt to fetch up to three current previews was unavailable, so it supplies no real measurement evidence. Rectangles are an approximation and can retain background or miss undetected people; the real-photo gate remains open.

An approved reference keeps its analyzed settings. Exposure uses it only with a reliable face; otherwise the normal calculation is retained and the fallback is explained. Other people at the same effective camera exposure keep their brightness; different exposure is matched subject to the same caps. RAW white balance follows the reference only when a frame has no own skin correction. Reference identity/settings are read again before selecting it and before dependent writes; a changed reference stops the operation. Changing a reference rebuilds the plan, clears approvals (including failed/interrupted UI attempts), and cannot happen after apply starts. An interrupted revision derives an incomplete status and cannot be applied until resumed. Only exact scene inputs/policy/engine versions carry a reference to another pass; explicit change timestamps determine the latest choice, including resets in older sessions.

The WB result alarm compares adequately sampled white selections of similar size and warns if chroma grows by at least 1.5 Lab units. It skips stale previews and unavailable/small/changed-area references. A warning never changes a verified Develop write into a failed write or triggers a corrective write. It cannot establish natural skin colour, spatial identity of white objects or quality. Unavailable after-edit measurements produce a review warning while preserving setting verification. The focused review UI distinguishes these warnings from successful setting read-back; a restored edit no longer carries a current-result review recommendation. “Show in Lightroom” and selection restoration remain unverified inside the real plug-in; mock protocol tests already cover selection.

Seven mutations in an isolated temporary source copy were detected by the intended tests: ignoring model identity; omitting reference staleness checks; retaining apply permission during a plan revision; permitting reference changes after apply starts; disabling the WB regression alarm; accepting invalid highlight curves; and accepting an uncovered face. Independent review found and corrected stale-reference use, misleading no-face reference exposure, ordering of explicit choices in older sessions, and approval clearing on interrupted replans.

The full simulated suite passed at 203/203; the signed scratch app build and all 22 analyzer checks passed. Six native app screenshots were rendered from synthetic demo sessions (Keychain disabled, mock Lightroom) and inspected for layout, including the planned/recovery screens and compact action bar. This verifies rendering, not a real Lightroom plug-in interaction.

No real Lightroom writes or restores were made for this implementation. No confidence threshold, hard cap, strength fraction, profile or preset was changed. The photographer's finished edits/ratings are still needed for calibration; G1, G3 and G4 are not claimed passed.

## Randomized reliability checks (November 13, 2026, simulated only)

`tests/fuzz.test.mjs`, seeded and reproducible. **Planner:** 4,000 random scenes on every run (64,000 in a one-off hunt, no failures): the same input always gives the same plan, photo order in memory doesn't matter, nothing the planner proposes is rejected by its own safety limits, every change stays within the strength and hard caps from the photo's origin, nothing is proposed below the 70% floor, below the 82% bar only exposure and white balance move, disabled groups and approved references are never changed. Reintroducing three known bugs (the Kelvin rounding overshoot, tone below the bar, the ignored floor) fails it. **Crash recovery:** a real apply-and-restore journal cut at every third byte reopens without error, never as "damaged", shows "interrupted" exactly when a write or restore was in flight, and never reports more photos changed or restored than the surviving records prove. The full suite ran five times in a row without a failure. None of this measures edit quality.

## Skin-first consistency rules (November 13, 2026, offline replay of real assessments + simulated)

`TonePilot/Benchmarks/replay.mjs` re-plans the owner's stored sessions with the current rules: the journals already hold each photo's measurements and AI assessment, so no Lightroom call, no AI call and no write is made. 14 distinct scenes with at least two measured faces (12 of them RAW), deliberate looks not counted.

| | Skin-brightness spread, average | Scenes more / less even | White-balance settings spread (RAW), average |
|---|---|---|---|
| As shot | 0.57 EV | — | 11.9 mired, tint 4.5 |
| Previous rules (0.6.2 + unreleased), Balanced | 0.53 EV | 3 / 0 | 14.2 mired, tint 4.6 |
| New rules, Balanced | 0.51 EV | 5 / 0 | 10.6 mired, tint 3.6 |
| New rules, Stronger | 0.51 EV | 5 / 0 | 10.0 mired, tint 3.8 |

These November replay numbers describe planned settings. They used earlier assessments. A later real read-only example for the November prompt is recorded below. Different people can have different natural brightness.

**Why there is no measured skin-colour target.** On 25 faces measured in these sessions, the measured skin hue did not separate the AI's verdicts ("too magenta" and "correct" both had a median hue of about 47°), did not follow the cast measured on white surfaces, and varied widely inside one scene (a* by up to 14, b* by up to 20). The current face sampling is too crude to steer tint by a skin number, so colour consistency comes from the shared scene white balance and the white-surface band, not from a measured skin target. Better sampling needs real previews.

**One real read-only run with the new prompt (November 13, 2026, 8 RAW frames of one scene, Balanced, GPT-6.1-Sol, nothing written).** All 8 frames were judged "too cool and magenta" (confidence 0.83–0.90), agreeing with the white surfaces measured in 7 of them (a* about +3.3, b* about −2.5). None needed review. Planned white-balance settings spread: 2.06 → 0.39 mired and tint 3 → 0 (every frame ends on tint 9 and 5059–5069 K). Skin brightness (7 faces, 0.62 EV apart) was left unchanged. One scene from one shoot: it shows the rules behave as designed on real input, not that the result looks right — nothing was applied or rated.

**The replay found a real bug** (fixed, with a failing test first): a photo already past the current strength's cumulative limit was moved back toward its origin against its own skin verdict.

Simulated: 219 tests. Disabling the evenness rule, the warm band, the shared-white-balance rule or the deliberate-look exclusion each fails the intended tests.

## Engine scaling (synthetic, `node TonePilot/Benchmarks/scale.mjs`)

| Photos | Scenes | Journal | Append (fsync) | Apply journaling | Scene grouping | Planning | Full fold | Heap |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 20 | 1 | 50 KB | 4.1 ms/record | 8.2 ms/photo | 3.5 ms | 3.4 ms | 3.7 ms | +0 MB |
| 100 | 3 | 248 KB | 4.1 ms/record | 8.0 ms/photo | 1.9 ms | 1.9 ms | 2.9 ms | +2 MB |
| 500 | 13 | 1.2 MB | 4.1 ms/record | 7.8 ms/photo | 5.9 ms | 6.4 ms | 21 ms | +6 MB |

End to end through the engine CLI and mock bridge at 20 photos (instant AI): 56 ms/photo to analyze, 48 ms per verified write including the after-edit check, 19 ms per restore.

Conclusion: the engine itself is not the bottleneck at 500 photos; AI latency and token cost are.

**Selection interlock.** v0.5.0 re-read the whole Lightroom selection before every write: n metadata rows per photo, O(n²) per apply. It now reads the full selection at the start, every 25 photos and before the last photo, and one sampled row otherwise (count plus one photo at a rotating position, escalating to a full read on any mismatch). Rows Lightroom must read during one apply, counted exactly:

| Photos | Before | Now |
|---:|---:|---:|
| 20 | 420 | 59 |
| 100 | 10,100 | 596 |
| 500 | 250,500 | 10,980 |

The trade-off: a selection change is now noticed within 25 photos (usually sooner, when the sample lands on a changed photo) instead of at the next photo. Writes in that window still go only to authorized photos and still pass the per-photo identity and staleness checks; the interlock signals the photographer's intent, it is not what prevents a wrong write.

## Not yet measured

- **TonePilot Cloud (`TonePilot/Cloud`) has never been deployed or called Bedrock.** It is simulated only: the handler runs locally against an in-memory usage store and the mock model. The SAM template is not validated (`sam validate` not run: SAM CLI not installed), the IAM resource ARN for the model is unverified, and its latency, token use and cost are estimates, not measurements.

- **TonePilot's own Lightroom plug-in (`TonePilot/LightroomPlugin`) has never run inside Lightroom.** Its Lua parses under Lua 5.1 rules (LuaJIT, the 5.1-compatible interpreter; Lightroom embeds Lua 5.1) and under `luac` 5.5, and its self-test passes on both, but it is exercised only against stub SDK objects; the engine is tested only against a mock of its protocol. Snapshot support (`createDevelopSnapshot`), the History step name, and whether any `full` Develop value changes without an edit are unverified.

- Any restore on real photos, and the controlled sandbox cycle (gate G1).
- Any multi-scene gallery; flash, tungsten or mixed light on real data.
- Photographic quality, acceptance, regressions, time saved (gate G3).
- Memory and responsiveness of Lightroom itself during a long job.
- Behaviour with Lightroom closed mid-job on real hardware (simulated only).
