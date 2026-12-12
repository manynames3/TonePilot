// Scene grouping, scene-consistent decisions and editing-direction policy.
// These tests prove the rules do what they claim on synthetic evidence. They do NOT
// prove the edits look better to a photographer; that needs the blind benchmark.
import assert from 'node:assert/strict';
import {test} from 'node:test';
import {groupScenes, parseCaptureTime, breakBetween, sceneFeatures, ev100} from '../Engine/scenes.mjs';
import {decide, newClipFraction, median} from '../Engine/harmonize.mjs';
import {resolvePolicy, mired} from '../Engine/policy.mjs';
import {normalizeAssessment, buildPrompt, ASSESSMENT_SCHEMA} from '../Engine/ai.mjs';

const ALL = {wb: true, exposure: true, tone: true};
const caps = {supported: true, wb: true, exposure: true, tone: true};
let n = 0;
function photo({face = 0.12, ai = {}, baseline = {}, clipAtEV, hue, time, flash = 'Did not fire', camera = 'R5', iso = 'ISO 400', temp} = {}) {
  const id = String(++n);
  const b = {WhiteBalance: 'As Shot', Temperature: temp ?? 5200, Tint: 4, Exposure2012: 0, Highlights2012: 0, Shadows2012: 0, Whites2012: 0, Blacks2012: 0, ...baseline};
  return {id, state: 'baselined', baseline: b, origin: {...b}, capabilities: caps,
    identity: {captureTime: time || '2026-06-01 15:00:' + String(n % 60).padStart(2, '0')},
    exif: {cameraModel: camera, flash, aperture: 'f / 2.8', shutterSpeed: '1/250 sec', isoSpeedRating: iso},
    metrics: {subject: face ? {method: 'face', luma: face} : {method: 'none'}, clip: {channel: 0.001},
      clipAtEV: clipAtEV || Array(20).fill(0.001), faces: face ? [{luma: face, hue: hue ?? 55}] : [], grid: Array(48).fill(50)},
    ai: {skip: false, confidence: 0.95, scene: 's', illuminant: 'daylight', mixedLighting: false, backlit: false, intent: 'none',
      skinCast: 'none', subjectExposure: 'ok', proposed: {}, reason: 'fine', ...ai}};
}
const scene = photos => [{id: 'S1', photos: photos.map(p => p.id), reference: photos[0].id, flash: false}];
const ev = (d, p) => (d[p.id].changes.Exposure2012 ?? p.baseline.Exposure2012) - p.baseline.Exposure2012;

test('capture times parse across Lightroom locale formats', () => {
  const a = parseCaptureTime('10/10/25 3:02:59 PM'), b = parseCaptureTime('2025-10-10 15:02:59');
  assert.equal(a, b);
  assert.equal(parseCaptureTime('2025:10:10 15:02:59'), b);
  assert.equal(parseCaptureTime('Oct 10, 2025 at 3:02:59 PM'), b);
  assert.equal(parseCaptureTime('12/1/25 12:05:00 AM'), Date.UTC(2025, 11, 1, 0, 5, 0));
  assert.equal(parseCaptureTime('garbage'), null);
  assert.ok(Math.abs(ev100({fNumber: 'f / 2.8', exposureTime: '1/250 sec', iso: 'ISO 400'}) - 8.94) < 0.05);
});

test('scenes split on time gaps, flash, camera body, light level and light colour — and only then', () => {
  n = 0;
  const t = m => '2026-06-01 15:' + String(m).padStart(2, '0') + ':00';
  const ps = [photo({time: t(0)}), photo({time: t(1)}), photo({time: t(2)}),
    photo({time: t(40)}),                                 // 38 min gap
    photo({time: t(41), flash: 'Did fire'}),              // flash on
    photo({time: t(42), flash: 'Did fire', camera: 'Z9'}),// second shooter
    photo({time: t(43), flash: 'Did fire', camera: 'Z9', iso: 'ISO 6400', temp: 3000})]; // much darker, tungsten
  const scenes = groupScenes(ps);
  assert.deepEqual(scenes.map(s => s.photos.length), [3, 1, 1, 1, 1]);
  assert.match(scenes[1].startedBecause.join(), /min gap/);
  assert.match(scenes[2].startedBecause.join(), /flash turned on/);
  assert.match(scenes[3].startedBecause.join(), /camera/);
  assert.match(scenes[4].startedBecause.join(), /light level|light colour/);
  // Small changes inside a scene do not split it.
  const a = sceneFeatures(photo({time: t(0)})), b = sceneFeatures(photo({time: t(3), iso: 'ISO 640'}));
  assert.equal(breakBetween(a, b).split, false);
});

test('a reframing seconds apart is the same light; the same change minutes later is a new scene', () => {
  // Observed on real iPhone frames 8 s apart: grid ΔE 22.5 from a new framing, same shade.
  const grid = v => Array.from({length: 16}, () => [v, 0, 0]).flat();
  const a = {captureMs: 0, camera: 'iPhone', serial: null, flash: false, ev: 6.25, wbMired: null, grid: grid(50)};
  assert.equal(breakBetween(a, {...a, captureMs: 8000, grid: grid(72.5)}).split, false);
  assert.equal(breakBetween(a, {...a, captureMs: 5 * 60000 + 1, grid: grid(72.5)}).split, true);
});

test('tiny faces and undersized previews are not trusted as exposure anchors', () => {
  n = 0;
  const policy = resolvePolicy('Natural', 'Stronger');
  const ps = [photo({face: 0.12}), photo({face: 0.12}), photo({face: 0.05, ai: {subjectExposure: 'under', proposed: {Exposure2012: 0.3}}})];
  ps[2].metrics.subject.area = 0.0036;                     // 0.36% of the frame, as observed
  let d = decide({photos: ps, scenes: scene(ps), policy, enabled: ALL});
  assert.ok(Math.abs(ev(d, ps[2]) - 0.3) < 0.011, 'falls back to the per-photo judgment');
  assert.match(d[ps[2].id].rationale[0], /Per-photo assessment/);
  ps[2].metrics.subject.area = 0.05; ps[2].metrics.width = 416; ps[2].metrics.height = 312;
  d = decide({photos: ps, scenes: scene(ps), policy, enabled: ALL});
  assert.match(d[ps[2].id].rationale[0], /Per-photo assessment/);
});

test('exposure is matched across a scene from the median of the model\'s judgments', () => {
  n = 0;
  const policy = resolvePolicy('Natural', 'Stronger');
  // Same couple, same light, but the camera's exposure drifted (1/400 s instead of 1/250 s):
  // one frame 0.6 EV darker. The model judged two frames correct and one under; the darker
  // frame is brought to the scene, not to a global target.
  const ps = [photo({face: 0.12}), photo({face: 0.12}), photo({face: 0.08, ai: {subjectExposure: 'under', proposed: {Exposure2012: 0.5}}})];
  ps[2].exif.shutterSpeed = '1/400 sec';
  const d = decide({photos: ps, scenes: scene(ps), policy, enabled: ALL});
  assert.equal(d[ps[0].id].status, 'skipped');
  assert.equal(d[ps[1].id].status, 'skipped');
  assert.equal(d[ps[2].id].status, 'proposed');
  assert.ok(Math.abs(ev(d, ps[2]) - Math.log2(0.12 / 0.08)) < 0.02, 'darker frame lifted by the measured gap');
  const after = ps.map(p => p.metrics.subject.luma * 2 ** ev(d, p));
  assert.ok(Math.log2(Math.max(...after) / Math.min(...after)) < 0.05, 'face brightness spread collapses');
  assert.match(d[ps[2].id].rationale[0], /matched to the scene/);
});

test('strength scales the correction and its limits; disagreeing judgments are not averaged', () => {
  n = 0;
  const mk = () => { const ps = [photo({face: 0.05, ai: {subjectExposure: 'under', proposed: {Exposure2012: 1.4}}})]; return ps; };
  const at = s => { const ps = mk(); return ev(decide({photos: ps, scenes: scene(ps), policy: resolvePolicy('Natural', s), enabled: ALL}), ps[0]); };
  const [subtle, balanced, stronger] = [at('Subtle'), at('Balanced'), at('Stronger')];
  assert.ok(subtle < balanced && balanced < stronger, [subtle, balanced, stronger].join());
  assert.equal(subtle, 0.35); assert.equal(balanced, 0.6); assert.equal(stronger, 1.0);
  n = 0;
  const ps = [photo({face: 0.1, ai: {subjectExposure: 'under', proposed: {Exposure2012: 1.0}}}),
    photo({face: 0.1, ai: {subjectExposure: 'over', proposed: {Exposure2012: -0.8}}})];
  const d = decide({photos: ps, scenes: scene(ps), policy: resolvePolicy('Natural', 'Stronger'), enabled: ALL});
  assert.ok(d[ps[0].id].warnings.some(w => /Judged differently/.test(w)));
  // Equal faces judged in opposite directions: neither is averaged, and neither is applied
  // (it would pull the scene apart); both are left for the photographer.
  for (const p of ps) { assert.equal(d[p.id].status, 'flagged'); assert.match(d[p.id].reason, /less even/); assert.equal(ev(d, p), 0); }
});

test('one outlier frame does not switch off scene matching for the others', () => {
  n = 0;
  const policy = resolvePolicy('Natural', 'Stronger');
  const ps = [photo({face: 0.12}), photo({face: 0.12}), photo({face: 0.08, ai: {subjectExposure: 'under', proposed: {Exposure2012: 0.5}}}),
    photo({face: 0.12, ai: {subjectExposure: 'under', proposed: {Exposure2012: 1.0}}})];   // the odd one out
  ps[2].exif.shutterSpeed = '1/400 sec';   // its camera exposure drifted
  const d = decide({photos: ps, scenes: scene(ps), policy, enabled: ALL});
  assert.match(d[ps[2].id].rationale[0], /matched to the scene \(3 agreeing frames\)/);
  assert.ok(d[ps[3].id].warnings.some(w => /Judged differently/.test(w)));
  // Its face measures like the others', so its own +1.0 EV would pull the scene apart: left for the photographer.
  assert.equal(d[ps[3].id].status, 'flagged'); assert.match(d[ps[3].id].reason, /less even/);
  assert.ok(ev(d, ps[2]) > 0, 'the rest of the scene is still matched');
});

test('one confidence bar at every strength; skipped and uncertain photos are never edited', () => {
  n = 0;
  const ps = [photo({ai: {confidence: 0.85, subjectExposure: 'under', proposed: {Exposure2012: 0.5}}}),
    photo({ai: {skip: true, reason: 'Intentional silhouette'}}),
    photo({ai: {confidence: 0.79, subjectExposure: 'under', proposed: {Exposure2012: 0.5}}})];
  for (const strength of ['Subtle', 'Balanced', 'Stronger']) {
    const d = decide({photos: ps, scenes: scene(ps), policy: resolvePolicy('Natural', strength), enabled: ALL});
    assert.equal(d[ps[0].id].status, 'proposed', strength);
    assert.equal(d[ps[1].id].status, 'skipped'); assert.deepEqual(d[ps[1].id].changes, {});
    assert.equal(d[ps[2].id].status, 'flagged', strength + ' must not lower the bar');
  }
});

test('a dark face gets the largest safe slider step even when a coarse highlight step would discard the correction', () => {
  const policy = resolvePolicy('Natural', 'Stronger');
  const p = photo({face: 0.05, ai: {subjectExposure: 'under', proposed: {Exposure2012: 0.52}},
    clipAtEV: [0.001, ...Array(19).fill(0.006)]});
  const d = decide({photos: [p], scenes: scene([p]), policy, enabled: ALL});
  assert.equal(ev(d, p), 0.09);
  assert.ok(newClipFraction(p.metrics, 0.09) <= policy.maxNewClipFraction + 1e-9);
  assert.ok(newClipFraction(p.metrics, 0.10) > policy.maxNewClipFraction);
});

test('scene matching never darkens an underexposed face or lifts an overexposed one', () => {
  for (const [face, subjectExposure, Exposure2012] of [[0.14, 'under', 0.1], [0.10, 'over', -0.1]]) {
    const p = photo({face, iso: 'ISO 800', ai: {subjectExposure, proposed: {Exposure2012}}});
    const ps = [photo(), photo(), p];
    const d = decide({photos: ps, scenes: scene(ps), policy: resolvePolicy('Natural', 'Stronger'), enabled: ALL});
    assert.equal(ev(d, p), 0);
    assert.equal(d[p.id].status, 'flagged');
    assert.doesNotMatch(d[p.id].rationale.join(' '), /matched to the scene/);
  }
});

test('a highlight-limited pair keeps the largest common safe lift in either order', () => {
  for (const reverse of [false, true]) {
    const ai = {subjectExposure: 'under', proposed: {Exposure2012: 0.5}};
    const ps = [photo({ai}), photo({ai, clipAtEV: [...Array(4).fill(0.001), ...Array(16).fill(0.1)]})];
    if (reverse) ps.reverse();
    const d = decide({photos: ps, scenes: scene(ps), policy: resolvePolicy('Natural', 'Stronger'), enabled: ALL});
    for (const p of ps) {
      assert.equal(ev(d, p), 0.2);
      assert.equal(d[p.id].status, 'proposed');
      assert.doesNotMatch(d[p.id].rationale.join(' '), /\+0\.50 EV/);
    }
  }
});

test('an underexposed face blocked by highlights is called out even when white balance can be fixed', () => {
  for (const wb of [true, false]) {
    const p = photo({clipAtEV: Array(20).fill(0.1), ai: {subjectExposure: 'under', proposed: {Exposure2012: 0.5},
      skinTone: {verdict: 'too-cool', temperatureShift: 250, tintShift: 0}}});
    const d = decide({photos: [p], scenes: scene([p]), policy: resolvePolicy('Natural', 'Stronger'), enabled: {...ALL, wb}})[p.id];
    assert.equal(d.status, wb ? 'proposed' : 'flagged');
    assert.ok(d.reviewRecommended);
    assert.match(wb ? d.warnings.join(' ') : d.reason, /highlight/i);
    assert.ok(!('Exposure2012' in d.changes));
  }
});

test('a scene without a safe lift reports zero planned EV instead of claiming a sub-threshold change', () => {
  const p = photo({face: 0.03, ai: {subjectExposure: 'under', proposed: {Exposure2012: 0.6}},
    clipAtEV: Array(20).fill(0.016)});
  const d = decide({photos: [p], scenes: scene([p]), policy: resolvePolicy('Natural', 'Balanced'), enabled: ALL})[p.id];
  assert.equal(d.status, 'flagged');
  assert.doesNotMatch(d.rationale.join(' '), /limited to \+0\.01/);
  assert.match(d.rationale.join(' '), /unchanged.*highlight/i);
});

test('highlight protection limits brightening when it would clip detail', () => {
  n = 0;
  const steep = Array.from({length: 20}, (_, i) => 0.001 + (i + 1) * 0.002);   // clips fast
  const ps = [photo({face: 0.06, clipAtEV: steep, ai: {subjectExposure: 'under', proposed: {Exposure2012: 0.8}}})];
  const policy = resolvePolicy('Natural', 'Stronger');
  const d = decide({photos: ps, scenes: scene(ps), policy, enabled: ALL});
  const e = ev(d, ps[0]);
  assert.ok(e < 0.8 && e >= 0, 'brightening reduced');
  assert.ok(newClipFraction(ps[0].metrics, e) <= policy.maxNewClipFraction + 1e-9);
  assert.ok(d[ps[0].id].rationale.some(r => /protect highlight/.test(r)));
});

test('white balance: auto-WB drift is synced within a scene; mixed light is left alone', () => {
  n = 0;
  const temps = [5000, 5600, 5300];
  const ps = temps.map(t => photo({temp: t}));
  const d = decide({photos: ps, scenes: scene(ps), policy: resolvePolicy('Natural', 'Stronger'), enabled: ALL});
  const out = ps.map(p => d[p.id].changes.Temperature ?? p.baseline.Temperature);
  const spread = Math.max(...out.map(mired)) - Math.min(...out.map(mired));
  assert.ok(spread < 4, 'mired spread after sync: ' + spread.toFixed(1));
  assert.ok(d[ps[1].id].rationale.some(r => /drifted/.test(r)));
  n = 0;
  const mixed = temps.map(t => photo({temp: t, ai: {mixedLighting: true}}));
  const m = decide({photos: mixed, scenes: scene(mixed), policy: resolvePolicy('Natural', 'Stronger'), enabled: ALL});
  assert.ok(mixed.every(p => !('Temperature' in m[p.id].changes)));
  assert.ok(m[mixed[0].id].warnings.some(w => /Mixed lighting/.test(w)));
});

test('looks produce distinct, predictable outcomes using only writable controls', () => {
  const run = look => {
    n = 0;
    const ps = [photo({face: 0.12}), photo({face: 0.12})];
    const d = decide({photos: ps, scenes: scene(ps), policy: resolvePolicy(look, 'Balanced'), enabled: ALL});
    return d[ps[0].id];
  };
  const natural = run('Natural'), airy = run('Soft & airy'), scene_ = run('True to scene');
  assert.deepEqual(natural.changes, {}, 'nothing to fix: Natural leaves a correct photo alone');
  assert.deepEqual(scene_.changes, {});
  assert.ok(airy.changes.Exposure2012 > 0 && airy.changes.Shadows2012 > 0 && airy.changes.Blacks2012 > 0 && airy.changes.Highlights2012 < 0);
  n = 0;
  const lowKey = [photo({face: 0.03, ai: {intent: 'low-key', subjectExposure: 'under', proposed: {Exposure2012: 0.6}}})];
  const keep = decide({photos: lowKey, scenes: scene(lowKey), policy: resolvePolicy('True to scene', 'Balanced'), enabled: ALL});
  assert.deepEqual(keep[lowKey[0].id].changes, {});
  assert.ok(keep[lowKey[0].id].rationale.some(r => /intentional low-key/.test(r)));
  const natural_ = decide({photos: lowKey, scenes: scene(lowKey), policy: resolvePolicy('Natural', 'Balanced'), enabled: ALL});
  assert.deepEqual(natural_[lowKey[0].id].changes, {}, 'deliberate looks are preserved in every direction');
  n = 0;
  const colour = [photo({temp: 5000, ai: {intent: 'creative-colour', proposed: {Temperature: 5600}}})];
  assert.deepEqual(decide({photos: colour, scenes: scene(colour), policy: resolvePolicy('True to scene', 'Stronger'), enabled: ALL})[colour[0].id].changes, {});
  assert.ok('Temperature' in decide({photos: colour, scenes: scene(colour), policy: resolvePolicy('Natural', 'Stronger'), enabled: ALL})[colour[0].id].changes);
});

test('skin-hue outliers inside a scene are flagged for review, not auto-corrected', () => {
  n = 0;
  const ps = [photo({hue: 55}), photo({hue: 56}), photo({hue: 40})];
  const d = decide({photos: ps, scenes: scene(ps), policy: resolvePolicy('Natural', 'Balanced'), enabled: ALL});
  assert.ok(d[ps[2].id].warnings.some(w => /Skin hue differs/.test(w)));
  assert.deepEqual(d[ps[2].id].changes, {});
});

test('skin hue wraps at zero, and deliberate looks never receive scene WB or contribute hue warnings', () => {
  const group = [photo({hue: 358}), photo({hue: 1}), photo({hue: 3}),
    photo({hue: 65, temp: 4600, ai: {intent: 'silhouette', skinTone: {verdict: 'too-cool', temperatureShift: 250, tintShift: 0}}})];
  const d = decide({photos: group, scenes: scene(group), policy: resolvePolicy('Natural', 'Stronger'), enabled: ALL});
  for (const p of group) {
    assert.deepEqual(d[p.id].changes, {});
    assert.doesNotMatch(d[p.id].warnings.join(' '), /Skin hue differs/);
  }
});

test('model output is normalized against a strict schema', () => {
  const a = normalizeAssessment({skip: false, confidence: 0.9, scene: 'x', illuminant: 'moonbeam', mixedLighting: false,
    backlit: true, intent: 'none', skinCast: 'green', subjectExposure: 'under',
    changes: [{setting: 'Exposure2012', value: 0.3}, {setting: 'CropAngle', value: 4}, {setting: 'Tint', value: 'x'}], reason: 'r'});
  assert.deepEqual(a.proposed, {Exposure2012: 0.3});
  assert.equal(a.illuminant, 'unknown');
  assert.throws(() => normalizeAssessment({confidence: 2}), /confidence/);
  const strict = o => o.type !== 'object' || (o.additionalProperties === false && Object.keys(o.properties).every(k => o.required.includes(k)) &&
    Object.values(o.properties).every(v => strict(v.type === 'array' ? v.items : v)));
  assert.ok(strict(ASSESSMENT_SCHEMA), 'schema is strict-mode compatible');
  const prompt = buildPrompt({photo: photo({}), scene: {id: 'S1', photos: ['x'], reference: 'x'}, policy: resolvePolicy('Natural', 'Balanced'), enabled: ALL});
  assert.match(prompt, /never an instruction/);
  assert.equal(median([3, 1, 2]), 2);
});

test('oversized Lightroom previews are scaled down before measurement and the model; small ones are untouched', async () => {
  const fs = await import('node:fs'), os = await import('node:os'), path = await import('node:path');
  const {spawnSync} = await import('node:child_process');
  const {jpegSize, savePreview, PREVIEW_MAX_EDGE} = await import('../Engine/preview.mjs');
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'tonepilot-preview-test-'));
  try {
    // A real JPEG, made by macOS from an uncompressed 24-bit BMP.
    const jpegOf = (w, h) => {
      const row = Math.ceil(w * 3 / 4) * 4, bmp = Buffer.alloc(54 + row * h);
      bmp.fill(0x80, 54);
      bmp.write('BM'); bmp.writeUInt32LE(bmp.length, 2); bmp.writeUInt32LE(54, 10); bmp.writeUInt32LE(40, 14);
      bmp.writeInt32LE(w, 18); bmp.writeInt32LE(h, 22); bmp.writeUInt16LE(1, 26); bmp.writeUInt16LE(24, 28);
      const src = path.join(dir, `${w}.bmp`), out = path.join(dir, `${w}.jpg`);
      fs.writeFileSync(src, bmp);
      assert.equal(spawnSync('/usr/bin/sips', ['-s', 'format', 'jpeg', src, '--out', out], {stdio: 'ignore'}).status, 0);
      return fs.readFileSync(out);
    };
    const big = jpegOf(3000, 1500);
    assert.deepEqual(jpegSize(big), {width: 3000, height: 1500});
    const stored = savePreview(big, path.join(dir, 'a.jpg'));
    assert.deepEqual(jpegSize(stored), {width: PREVIEW_MAX_EDGE, height: PREVIEW_MAX_EDGE / 2});
    assert.deepEqual(fs.readFileSync(path.join(dir, 'a.jpg')), stored);

    const small = jpegOf(640, 427);
    assert.equal(savePreview(small, path.join(dir, 'b.jpg')), small);   // never upscaled
    assert.equal(jpegSize(Buffer.from('not a jpeg')), null);
  } finally { fs.rmSync(dir, {recursive: true, force: true}); }
});

test('strength changes how far TonePilot moves a photo, never how sure it must be', () => {
  const [subtle, balanced, stronger] = ['Subtle', 'Balanced', 'Stronger'].map(s => resolvePolicy('Natural', s));
  assert.equal(subtle.minConfidence, balanced.minConfidence);
  assert.equal(stronger.minConfidence, balanced.minConfidence, 'Stronger must not admit photos the evidence is less sure about');
  assert.ok(subtle.caps.Exposure2012 < balanced.caps.Exposure2012 && balanced.caps.Exposure2012 < stronger.caps.Exposure2012);
});

test('different people under the same light and camera exposure keep their own brightness', () => {
  n = 0;
  // Same settings, same light: a darker-skinned guest's face reads ~0.4 EV darker than the bride's
  // (inside the window where frames count as agreeing, so only the new rule protects it).
  const light = photo({face: 0.16}), deeper = photo({face: 0.115}), mid = photo({face: 0.15});
  const ps = [light, deeper, mid];
  const d = decide({photos: ps, scenes: scene(ps), policy: resolvePolicy('Natural', 'Balanced'), enabled: ALL});
  assert.ok(Math.abs(ev(d, deeper)) < 0.05, 'not brightened toward someone else: ' + ev(d, deeper));
  // Real exposure drift (shutter ~½ stop faster, face ~0.4 EV darker): that frame is matched.
  n = 0;
  const a = photo({face: 0.16}), b = photo({face: 0.15}), drift = photo({face: 0.115});
  drift.exif.shutterSpeed = '1/350 sec';
  const d2 = decide({photos: [a, b, drift], scenes: scene([a, b, drift]), policy: resolvePolicy('Natural', 'Balanced'), enabled: ALL});
  assert.ok(ev(d2, drift) > 0.25, 'exposure drift is still corrected: ' + ev(d2, drift));
});

test('same camera exposure: the scene\'s shared judgment is used, so one frame\'s model noise is not applied', () => {
  n = 0;
  const ps = [photo({face: 0.12}), photo({face: 0.12}), photo({face: 0.12, ai: {subjectExposure: 'under', proposed: {Exposure2012: 0.4}}})];
  const d = decide({photos: ps, scenes: scene(ps), policy: resolvePolicy('Natural', 'Balanced'), enabled: ALL});
  assert.ok(Math.abs(ev(d, ps[2])) < 0.05, 'noise on one identical frame is absorbed: ' + ev(d, ps[2]));
  // A frame already adjusted in Lightroom (+0.5 EV) is no longer at the same exposure as its neighbours.
  n = 0;
  const edited = [photo({face: 0.12}), photo({face: 0.12}), photo({face: 0.165, baseline: {Exposure2012: 0.5}})];   // ~0.46 EV brighter: inside the agreeing window
  const d2 = decide({photos: edited, scenes: scene(edited), policy: resolvePolicy('Natural', 'Stronger'), enabled: ALL});
  assert.ok(ev(d2, edited[2]) < -0.4, 'matched back toward the scene: ' + ev(d2, edited[2]));
});

test('flash frames are matched by face brightness: flash output varies even when camera settings do not', () => {
  n = 0;
  const ps = [photo({face: 0.12, flash: 'Fired'}), photo({face: 0.12, flash: 'Fired'}), photo({face: 0.09, flash: 'Fired'})];
  const d = decide({photos: ps, scenes: [{id: 'S1', photos: ps.map(p => p.id), reference: ps[0].id, flash: true}],
    policy: resolvePolicy('Natural', 'Stronger'), enabled: ALL});
  assert.ok(Math.abs(ev(d, ps[2]) - Math.log2(0.12 / 0.09)) < 0.03, 'darker flash frame lifted by the measured gap: ' + ev(d, ps[2]));
});

test('rejections name the single evidence threshold', () => {
  n = 0;
  const p = photo({ai: {confidence: 0.79}});
  const d = decide({photos: [p], scenes: scene([p]), policy: resolvePolicy('Natural', 'Stronger'), enabled: ALL});
  assert.match(d[p.id].reason, /^Below the evidence threshold \(82%; model reported 79%, uncalibrated\)/);
});

test('below the confidence bar, an "under" verdict goes ahead only for a face the measurement shows is very dark', () => {
  n = 0;
  const dark = photo({face: 0.03, ai: {confidence: 0.78, subjectExposure: 'under', proposed: {Exposure2012: 0.5}}});
  const dim = photo({face: 0.09, ai: {confidence: 0.78, subjectExposure: 'under', proposed: {Exposure2012: 0.5}}});
  const low = photo({face: 0.03, ai: {confidence: 0.62, subjectExposure: 'under', proposed: {Exposure2012: 0.5}}});
  const policy = resolvePolicy('Natural', 'Balanced');
  const d = decide({photos: [dark], scenes: scene([dark]), policy, enabled: ALL});
  assert.equal(d[dark.id].status, 'proposed', d[dark.id].reason);
  assert.ok(ev(d, dark) > 0.2, 'brightened: ' + ev(d, dark));
  assert.match(d[dark.id].rationale.join(' '), /78%/);
  const d2 = decide({photos: [dim], scenes: scene([dim]), policy, enabled: ALL});
  assert.equal(d2[dim.id].status, 'flagged');
  assert.match(d2[dim.id].reason, /measurements? (do|does)n.t confirm|not confirmed/i);
  assert.equal(decide({photos: [low], scenes: scene([low]), policy, enabled: ALL})[low.id].status, 'flagged');
});

test('the prompt makes skin the reference and keeps background colour out of the verdict and the confidence', () => {
  const p = photo({});
  const text = buildPrompt({photo: p, scene: {id: 'S1', photos: [p.id], flash: false}, policy: resolvePolicy('Natural', 'Balanced'), enabled: {wb: true, exposure: true, tone: false}});
  assert.match(text, /background/i);
  assert.match(text, /never.*(lower|reduce).*confidence|confidence.*not.*(lowered|reduced)/is);
  assert.doesNotMatch(JSON.stringify(ASSESSMENT_SCHEMA.properties.skinTone.properties.verdict.enum), /mixed-light/);
  assert.equal(normalizeAssessment({confidence: 0.9, skinTone: {verdict: 'mixed-light'}}).skinTone.verdict, 'mixed-light', 'old sessions still read');
});

test('below the bar, a dark face does not confirm an "ok" verdict', () => {
  n = 0;
  const p = photo({face: 0.03, ai: {confidence: 0.75, subjectExposure: 'ok'}});
  const d = decide({photos: [p], scenes: scene([p]), policy: resolvePolicy('Natural', 'Balanced'), enabled: ALL});
  assert.equal(d[p.id].status, 'flagged');
});

test('below the bar, a dark-face confirmation lets only exposure through: the unconfirmed white balance and tone are not applied', () => {
  n = 0;
  const p = photo({face: 0.03, ai: {confidence: 0.75, subjectExposure: 'under', proposed: {Exposure2012: 0.5, Shadows2012: 30, Temperature: 5600, Tint: -4},
    skinTone: {verdict: 'too-cool-and-magenta', temperatureShift: 400, tintShift: -4, note: ''}}});
  const d = decide({photos: [p], scenes: scene([p]), policy: resolvePolicy('Natural', 'Balanced'), enabled: ALL});
  assert.equal(d[p.id].status, 'proposed', d[p.id].reason);
  const keys = Object.keys(d[p.id].changes);
  assert.deepEqual(keys, ['Exposure2012'], keys.join(','));
});

test('a bright background does not hold back exposure when measured people have highlight room', () => {
  const p = photo({ai: {subjectExposure: 'under', proposed: {Exposure2012: 0.5}}, clipAtEV: Array(20).fill(0.08)});
  p.metrics.subjectHighlights = {method: 'people', fraction: 0.4, clip: {channel: 0}, clipAtEV: Array(20).fill(0)};
  const d = decide({photos: [p], scenes: scene([p]), policy: resolvePolicy('Natural', 'Stronger'), enabled: ALL})[p.id];
  assert.equal(d.changes.Exposure2012, 0.5, JSON.stringify(d));
  assert.match(d.rationale.join(' '), /people|subject/i);
  assert.ok(d.warnings.some(w => /background/i.test(w)), 'background clipping is disclosed');
});

test('an approved scene reference keeps its current values and guides exposure without changing complexions', () => {
  const a = photo({face: 0.12, ai: {subjectExposure: 'under', proposed: {Exposure2012: 0.5}}});
  const b = photo({face: 0.06}); b.exif.shutterSpeed = '1/500 sec';
  const c = photo({face: 0.08});
  const sc = [{...scene([a, b, c])[0], referenceApproved: true}];
  const d = decide({photos: [a, b, c], scenes: sc, policy: resolvePolicy('Natural', 'Stronger'), enabled: ALL});
  assert.deepEqual(d[a.id].changes, {}, 'the approved baseline is already right');
  assert.equal(d[b.id].changes.Exposure2012, 1, 'one stop of measured camera exposure drift');
  // Same camera exposure and judged fine: possibly another complexion, so only a limited half-way move.
  assert.ok(d[c.id].changes.Exposure2012 > 0 && d[c.id].changes.Exposure2012 <= 0.3, 'limited: ' + JSON.stringify(d[c.id].changes));
  assert.match(d[b.id].rationale.join(' '), /approved reference/i);
});

test('people highlight protection retains clothing and falls back on missing, invalid or unreliable measurements', () => {
  const base = {method: 'people', fraction: 0.4, clip: {channel: 0}, clipAtEV: Array(20).fill(0)};
  const fixtures = [null, {...base, clipAtEV: []}, {...base, clipAtEV: [0.2, ...Array(19).fill(0)]},
    {...base, clip: {channel: NaN}}, {...base, fraction: 0}, {...base, clipAtEV: Array(20).fill(1.1)},
    {...base, clipAtEV: Array(20).fill(0.1)}];
  for (const h of fixtures) {
    const p = photo({ai: {subjectExposure: 'under', proposed: {Exposure2012: 0.5}}, clipAtEV: Array(20).fill(0.08)});
    p.metrics.subjectHighlights = h;
    const d = decide({photos: [p], scenes: scene([p]), policy: resolvePolicy('Natural', 'Stronger'), enabled: ALL})[p.id];
    assert.ok(!('Exposure2012' in d.changes), JSON.stringify(h));
  }
  for (const small of ['face', 'preview']) {
    const p = photo({ai: {subjectExposure: 'under', proposed: {Exposure2012: 0.5}}, clipAtEV: Array(20).fill(0.08)});
    p.metrics.subjectHighlights = base;
    if (small === 'face') p.metrics.subject.area = 0.001;
    else p.metrics.width = 320;
    const d = decide({photos: [p], scenes: scene([p]), policy: resolvePolicy('Natural', 'Stronger'), enabled: ALL})[p.id];
    assert.ok(!('Exposure2012' in d.changes), small);
  }
});

test('a reference without a measurable face keeps the ordinary exposure calculation and says so', () => {
  for (const area of [0, 0.001]) {
    const a = photo({face: area ? 0.12 : null});
    if (area) a.metrics.subject.area = area;
    const b = photo();
    const d = decide({photos: [a, b], scenes: [{...scene([a, b])[0], referenceApproved: true}],
      policy: resolvePolicy('Soft & airy', 'Stronger'), enabled: ALL});
    assert.deepEqual(d[a.id].changes, {});
    assert.equal(d[b.id].changes.Exposure2012, 0.2);
    assert.match(d[a.id].rationale.join(' '), /no reliable face/i);
    assert.doesNotMatch(d[b.id].rationale.join(' '), /approved reference/i);
  }
});

test('thumbnails: a small private JPEG per photo for identification; a preview that can\'t be scaled never blocks analysis', async () => {
  const fs = await import('node:fs'), os = await import('node:os'), path = await import('node:path');
  const {spawnSync} = await import('node:child_process');
  const {saveThumbnail, jpegSize, THUMB_MAX_EDGE} = await import('../Engine/preview.mjs');
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'tonepilot-thumb-test-'));
  try {
    const bmp = Buffer.alloc(54 + 1024 * 3 * 512); bmp.fill(0x80, 54);
    bmp.write('BM'); bmp.writeUInt32LE(bmp.length, 2); bmp.writeUInt32LE(54, 10); bmp.writeUInt32LE(40, 14);
    bmp.writeInt32LE(1024, 18); bmp.writeInt32LE(512, 22); bmp.writeUInt16LE(1, 26); bmp.writeUInt16LE(24, 28);
    fs.writeFileSync(path.join(dir, 'p.bmp'), bmp);
    spawnSync('/usr/bin/sips', ['-s', 'format', 'jpeg', path.join(dir, 'p.bmp'), '--out', path.join(dir, 'p.jpg')], {stdio: 'ignore'});
    const out = path.join(dir, 'thumbs', '101.jpg');
    assert.equal(saveThumbnail(path.join(dir, 'p.jpg'), out), true);
    assert.deepEqual(jpegSize(fs.readFileSync(out)), {width: THUMB_MAX_EDGE, height: THUMB_MAX_EDGE / 2});
    assert.equal(fs.statSync(out).mode & 0o777, 0o600);
    assert.equal(fs.statSync(path.dirname(out)).mode & 0o777, 0o700);
    assert.ok(fs.statSync(out).size < 40000, 'small: ' + fs.statSync(out).size);
    fs.writeFileSync(path.join(dir, 'bad.jpg'), 'not a jpeg');
    assert.equal(saveThumbnail(path.join(dir, 'bad.jpg'), path.join(dir, 'thumbs', 'bad.jpg')), false);
    assert.ok(!fs.existsSync(path.join(dir, 'thumbs', 'bad.jpg')), 'no broken file left behind');
  } finally { fs.rmSync(dir, {recursive: true, force: true}); }
});

test('a photo already past the current limit (applied at a larger strength) is never pushed back against its own evidence', () => {
  // Origin 3400 K, now 3100 K after an earlier Stronger pass; the skin is judged still too warm.
  const p = photo({baseline: {Temperature: 3100, Tint: 4, Exposure2012: 0.9}, ai: {confidence: 0.9, subjectExposure: 'under', proposed: {Exposure2012: 1.3},
    skinTone: {verdict: 'too-warm', temperatureShift: -150, tintShift: 0, note: ''}}});
  p.origin = {...p.baseline, Temperature: 3400, Exposure2012: 0};
  const d = decide({photos: [p], scenes: scene([p]), policy: resolvePolicy('Natural', 'Balanced'), enabled: ALL})[p.id];
  assert.ok(!('Temperature' in d.changes) || d.changes.Temperature < 3100, 'never warmer when the skin is too warm: ' + JSON.stringify(d.changes));
  assert.ok(!('Exposure2012' in d.changes) || d.changes.Exposure2012 > 0.9, 'never darker when the subject is under: ' + JSON.stringify(d.changes));
});

test('skin target is neutral to slightly warm: slight warmth is left alone, cool is corrected, strong warmth comes back only to the warm edge', async () => {
  const {offTarget, SKIN_TARGET} = await import('../Engine/colour.mjs');
  assert.equal(offTarget({a: 0.3, b: 2.2, source: 'white surfaces'}), null, 'slightly warm whites are on target');
  assert.equal(offTarget({a: 0, b: -2}).b, -2, 'cool is fully off target');
  assert.equal(offTarget({a: 0, b: 6}).b, 6 - SKIN_TARGET.warmB, 'too warm is measured from the warm edge');
  assert.equal(offTarget({a: 3, b: 1}).b, 0, 'magenta is still a cast; the warmth is not');
  const plan = whites => {
    const p = photo({ai: {skinTone: {verdict: 'correct', temperatureShift: 0, tintShift: 0, note: ''}}});
    p.metrics.whites = {...whites, fraction: 0.2}; p.metrics.width = 1024; p.metrics.height = 683;
    return decide({photos: [p], scenes: scene([p]), policy: resolvePolicy('Natural', 'Stronger'), enabled: ALL})[p.id].changes;
  };
  assert.ok(!('Temperature' in plan({a: 0, b: 2.2})), 'slightly warm: white balance untouched');
  assert.ok(plan({a: 0, b: -4}).Temperature > 5200, 'cool: warmed');
  const warm = plan({a: 0, b: 8}).Temperature, neutralised = 5200 - warm;
  assert.ok(warm < 5200 && neutralised > 0, 'clearly too warm: cooled');
});

test('the prompt states the skin target', () => {
  const text = buildPrompt({photo: photo({}), scene: {id: 'S1', photos: ['x'], reference: 'x'}, policy: resolvePolicy('Natural', 'Balanced'), enabled: ALL});
  assert.match(text, /neutral to slightly warm/);
});

test('hard rule: a plan never leaves a scene\'s skin brightness less even than it found it', () => {
  // The model wants the brightest face brighter still while judging its darker neighbours fine.
  const mk = () => [photo({face: 0.10}), photo({face: 0.10}), photo({face: 0.14, iso: 'ISO 1600', ai: {subjectExposure: 'under', proposed: {Exposure2012: 0.6}}})];
  let ps = mk(), d = decide({photos: ps, scenes: scene(ps), policy: resolvePolicy('Natural', 'Stronger'), enabled: ALL});
  assert.equal(d[ps[2].id].status, 'flagged');
  assert.match(d[ps[2].id].reason, /less even/);
  assert.deepEqual(d[ps[2].id].changes, {});
  // A neighbour the plan could not judge (the model skipped it) does not block a sound correction.
  ps = [photo({face: 0.06, ai: {subjectExposure: 'under', proposed: {Exposure2012: 0.6}}}), photo({face: 0.06, ai: {skip: true, reason: 'Silhouette'}})];
  d = decide({photos: ps, scenes: scene(ps), policy: resolvePolicy('Natural', 'Stronger'), enabled: ALL});
  assert.equal(d[ps[0].id].status, 'proposed');
});
