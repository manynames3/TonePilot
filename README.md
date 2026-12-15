<h1 align="center">TonePilot</h1>
<p align="center"><strong>Keep skin tones consistent as the light changes.</strong></p>
<p align="center">Start with your preset in Lightroom Classic. TonePilot groups portraits by light and suggests exposure and white balance for each frame. You choose what to apply.</p>

<p align="center">
  <a href="https://github.com/manynames3/TonePilot-Releases/releases/latest/download/TonePilot-macOS.zip"><img src="docs/download-mac.svg" width="282" alt="Download the latest TonePilot for Mac"></a><br>
  <sub>Apple silicon · macOS 14+ · Private developer preview · Sign in with an invited GitHub account</sub><br>
  <sub>Developer ID signed · Notarized by Apple · Use a backed-up test catalog only</sub>
</p>

![TonePilot showing two photos that need review after verifying ten edits in a twelve-photo pass](docs/screenshots/scene-review.png)

<sub>Simulated studio session. Ten edits verified, two photos to check. Verification covers the slider values. You judge the photographs.</sub>

## One shoot, different light

A couple steps from open shade into a warm reception hall. Syncing the same white balance across both scenes can shift skin tones. TonePilot lets you work through each lighting change while keeping your profile, masks and preset in place.

1. **Select up to 20 photos.** Start a first pass in TonePilot. Analysis leaves Lightroom untouched.
2. **Pick the frame you like.** Keep it as a scene reference. TonePilot checks faces, white surfaces and highlight headroom, and can keep an individual skin correction when the scene average would reverse it.
3. **Scan the changes.** Compare slider values side by side. Press **⌘↑** or **⌘↓** to move between photos and **⌘K** to toggle an edit. Proposals marked for review start unchecked. Open **Details** for measurements and confidence.
4. **Apply your picks.** The count includes selected edits in collapsed or filtered scenes. TonePilot checks for intervening edits and reads settings back from Lightroom.
5. **Go straight to exceptions.** After applying, see exposure and white balance counts, then use **Show in Lightroom** to check the frames that need attention. Choose **All** to revisit the full pass. **Compare my edits** shows how the sliders changed after your finishing touches.

## Try the private preview

[Download the latest Mac ZIP](https://github.com/manynames3/TonePilot-Releases/releases/latest/download/TonePilot-macOS.zip) · [Release notes and checksum](https://github.com/manynames3/TonePilot-Releases/releases/latest) · [Changelog](CHANGELOG.md)

If GitHub shows 404, sign in with an account that has access to the private downloads repository. Quit TonePilot, unzip the download and move the app to Applications, replacing the earlier copy. On first launch, look for the macOS confirmation and choose **Open**. Use copies of test photos in a disposable, backed-up catalog. Keep client work out of the preview.

- **Connect Lightroom Classic.** In **File → Plug-in Manager → [Lightroom MCP](https://github.com/Automaat/lightroom-mcp)**, click **Start Server**, then choose **Check again** in TonePilot. Setup checks the connection without reading your photo selection. Leave the plug-in in its current folder.
- **Check editing compatibility.** Lightroom MCP 0.27.0 can connect, but the bundled bridge cannot request the Develop settings needed for analysis, verification and restore. Editing was previously tested with 0.24.1. [Compatibility notes](TonePilot/Engine/README.md#lightroom-setup) cover the limitation. Use RAW files for white balance. The stock bridge cannot write relative white balance on JPEG, HEIC or TIFF.
- **Choose an AI service in Setup.** The default uses your signed-in Codex CLI. You can also use OpenAI Decisions, Amazon Bedrock or Anthropic. Plan limits or usage fees may apply.
- **Know what leaves your Mac.** Face detection and highlight measurements run locally. Your provider receives Lightroom previews, current Develop values, selected measurements and scene context. TonePilot requests previews up to 1,024 pixels and tries to resize oversized responses locally. Small identification thumbnails stay in the local session until you discard it.

## How much has been tested?

In earlier live tests, **46 of 46 writes** matched the settings read back from Lightroom, including 36 RAW white balance corrections. The real-catalog restore and interruption tests are still pending. Photographic quality and time savings have yet to be measured in a blind comparison.

[See the evidence](docs/EVIDENCE.md) · [Release criteria](docs/VALIDATION.md)

<details>
<summary><strong>Editing limits and recovery</strong></summary>

| | Subtle | Balanced | Stronger |
|---|---|---|---|
| Max exposure change (cumulative across runs) | ±0.35 EV | ±0.6 EV | ±1.0 EV |
| Max temperature change | ±12 mired (≈ ±350 K daylight) | ±20 mired | ±30 mired |
| Share of each computed correction applied | 60% | 80% | 100% |
| Model confidence needed (uncalibrated, same at every strength) | 82%, or 70% when the on-device measurements independently confirm the correction | same | same |

**Natural** targets consistent subjects with skin neutral to slightly warm. **Soft & airy** targets +0.2 EV brighter subjects with lifted shadows and blacks. **True to scene** ignores small corrections and preserves deliberate coloured light. Tone sliders are optional and off by default.

### Recovery and safeguards

- Analysis never writes. Applying and restoring need explicit confirmation.
- A crash-safe journal records every intended write *before* it happens. After a crash, force-quit or Lightroom closing, TonePilot reopens the affected session and settles it from Lightroom's actual values — it never assumes.
- Photos you edit after analysis are skipped. Restore only reverses TonePilot's own values while they're untouched; your later edits always win.
- Running TonePilot again can't push a photo past one pass's limits.
- Never touched: crop, masks, profiles, HSL, presets, metadata, ratings, export.
- On JPEG, HEIC and TIFF files white balance needs a bridge that can write Lightroom's relative white balance; without one TonePilot says so instead of guessing.
- API keys live only in the macOS Keychain and never reach the Lightroom bridge or any other helper process.

</details>

<details>
<summary><strong>AI services and benchmarks</strong></summary>

| In Setup | What it is | Cost | Measured so far |
|---|---|---|---|
| **ChatGPT subscription** (default) | GPT-6.1-Sol through your signed-in Codex CLI | Uses your ChatGPT plan | 10 real photos × 2 runs: same decision both times on 10/10; ~12,400 tokens and ~9 s per photo |
| **OpenAI Decisions** | GPT-6-Luna returning typed answers with a probability for every option | Your OpenAI API key, roughly $0.0003 a photo (estimate) | Built and tested against a fake API only |
| **Amazon Bedrock** | Claude in your AWS account: Opus/Sonnet/Haiku 5.5, or Sonnet 4.6 / Haiku 4.5 / Opus 4.6 | Your AWS bill | Sonnet 4.6, Haiku 4.5 and Opus 4.6 run on one real photo |
| **Anthropic API** | Claude with your API key | Pay per photo | Fake API only |

[`Benchmarks/compare-providers.mjs`](TonePilot/Benchmarks/README.md) runs any of them side by side on your own selection, read-only, and reports agreement, repeatability, tokens, time and cost. A [TonePilot Cloud backend](TonePilot/Cloud/README.md) (AWS, not deployed) lets licensed users run Claude on the owner's Bedrock account without holding any AWS credentials.

</details>

<details>
<summary><strong>Build from source and explore the project</strong></summary>

Building requires Xcode Command Line Tools and Node.js 18+. The Mac app bundles a Node.js runtime. TonePilot’s own experimental plug-in remains unverified inside Lightroom.

```bash
git clone https://github.com/manynames3/TonePilot.git
cd TonePilot
./TonePilot/build.sh
open ~/Applications/TonePilot.app
```

- [Audit of v0.4 and what changed](docs/AUDIT.md)
- [Evidence — real vs simulated vs unmeasured](docs/EVIDENCE.md)
- [Validation gates and protocols](docs/VALIDATION.md)
- [Competitive position and strategy](docs/COMPETITIVE.md)
- [Engine architecture and safety invariants](TonePilot/Engine/README.md)
- [Source, build and tests](TonePilot/README.md)
- [Private preview releases](docs/RELEASING.md)

</details>

TonePilot is independent of Adobe, OpenAI, Anthropic, Amazon and the Lightroom MCP project. Adobe Lightroom Classic is a trademark of Adobe. No license has been assigned. Public visibility does not grant redistribution rights.
