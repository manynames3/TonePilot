// How consistent is skin across a lighting scene? Plain measurements from the on-device
// analyzer, reported before the plan, as planned (exposure only: the one thing a preview
// predicts well) and as measured from Lightroom's fresh previews after applying.
// Ranges across the frames with a reliably measured face; different people legitimately
// differ, so this is a comparison of before and after, not a score against zero.
import {KEEP_INTENT} from './harmonize.mjs';
import {CAST_LIMITS, sliderJacobian} from './colour.mjs';
import {mired} from './policy.mjs';

const MIN_FACE_AREA = 0.004, MIN_EDGE = 500;
const face = m => {
  const s = m?.subject, f = m?.faces?.[0];
  if (s?.method !== 'face' || !(s.luma > 0.002) || (s.area ?? 1) < MIN_FACE_AREA) return null;
  if (m.width && Math.max(m.width, m.height || 0) < MIN_EDGE) return null;
  return {ev: Math.log2(s.luma), a: f?.lab?.[1] ?? null, b: f?.lab?.[2] ?? null};
};
const range = xs => { const v = xs.filter(Number.isFinite); return v.length > 1 ? Math.round((Math.max(...v) - Math.min(...v)) * 100) / 100 : null; };
const summary = faces => ({frames: faces.length, brightnessEV: range(faces.map(f => f.ev)),
  tint: range(faces.map(f => f.a)), warmth: range(faces.map(f => f.b))});

// The detector can pick up a different person after an edit. Require the same
// dominant group and sampling method, with substantial overlap of each patch.
export function comparableSubjects(before, after) {
  if (!face(before) || !face(after) || before.subject.count !== after.subject.count) return false;
  const count = before.subject.count ?? 1;
  for (let i = 0; i < count; i++) {
    const a = before.faces?.[i], b = after.faces?.[i];
    if (a?.sampling !== b?.sampling || !!a !== !!b) return false;
    if (!a?.box && !b?.box) continue; // Earlier measurements did not always record boxes.
    if (!a?.box || !b?.box) return false;
    const [x, y, w, h] = a.box, [u, v, s, t] = b.box;
    const overlap = Math.max(0, Math.min(x + w, u + s) - Math.max(x, u)) *
      Math.max(0, Math.min(y + h, v + t) - Math.max(y, v));
    if (!(overlap > 0 && overlap >= Math.max(w * h, s * t) / 2)) return false;
  }
  return true;
}

// Gross direction check for the same cheeks, never a target skin colour. The
// Jacobian is estimated for neutrals, so use it only to flag large reversals.
export function skinMovedAgainstWB({baseline, changes, metrics}, after) {
  if (!baseline?.Temperature || !(changes?.Temperature || changes?.Tint != null) || !comparableSubjects(metrics, after)) return false;
  const dm = mired(baseline.Temperature) - mired(changes.Temperature ?? baseline.Temperature);
  const dt = changes.Tint == null ? 0 : changes.Tint - baseline.Tint;
  const {perMired, perTint} = sliderJacobian(baseline.Temperature);
  const [a, b] = perMired.map((v, i) => dm * v + dt * perTint[i]);
  const length = Math.hypot(a, b);
  if (!(length > 0)) return false;
  return metrics.faces?.slice(0, metrics.subject.count).some((f, i) => {
    const g = after.faces[i];
    if (f.sampling !== 'cheeks' || !f.box || !f.lab || !g?.lab) return false;
    // In the cube-root region of Lab, an exposure gain scales a*, b* and L*+16 together.
    const gain = (g.lab[0] + 16) / (f.lab[0] + 16);
    const along = ((g.lab[1] - gain * f.lab[1]) * a + (g.lab[2] - gain * f.lab[2]) * b) / length;
    return along < -2 * CAST_LIMITS.minCast;
  }) ?? false;
}

// photos: session photos of one scene ({metrics, baseline, changes, state, post}).
export function sceneConsistency(photos) {
  // A deliberate look (silhouette, low-key) or a frame the model skipped is different on purpose: not counted.
  const rows = photos.filter(p => !p.ai?.skip && !KEEP_INTENT.has(p.ai?.intent)).map(p => ({p, f: face(p.metrics)})).filter(r => r.f);
  if (rows.length < 2) return null;
  const evChange = p => (p.changes?.Exposure2012 ?? p.baseline?.Exposure2012 ?? 0) - (p.baseline?.Exposure2012 ?? 0);
  // White-balance settings of the RAW frames: in one light they should end on the same values.
  const kelvin = photos.filter(p => typeof p.baseline?.Temperature === 'number' && typeof p.baseline?.Tint === 'number');
  const wb = pick => kelvin.length > 1 ? {whiteBalanceMired: range(kelvin.map(p => 1e6 / pick(p, 'Temperature'))), whiteBalanceTint: range(kelvin.map(p => pick(p, 'Tint')))} : {};
  const before = {...summary(rows.map(r => r.f)), ...wb((p, k) => p.baseline[k])};
  const planned = {frames: rows.length, brightnessEV: range(rows.map(r => r.f.ev + evChange(r.p))), ...wb((p, k) => p.changes?.[k] ?? p.baseline[k])};
  // Measured after applying: only when every frame that was changed has a fresh measurement.
  const after = rows.map(({p, f}) => {
    if (p.state !== 'applied') return ['skipped', 'flagged', 'restored'].includes(p.state) && !p.restoreConflict ? f : null;
    if (p.restoreConflict || (p.previewHash && (!p.post?.previewHash || p.previewHash === p.post.previewHash))) return null;
    const m = p.post?.metrics;
    return comparableSubjects(p.metrics, m) ? face(m) : null;
  });
  const measured = rows.some(r => r.p.state === 'applied') && after.every(Boolean) ? summary(after) : null;
  return {before, planned, measured};
}

// One plain sentence for the scene header and the report.
export function consistencyLine(c) {
  if (!c || c.before.brightnessEV === null) return null;
  const ev = v => v.toFixed(2) + ' EV';
  const head = 'Skin brightness across ' + c.before.frames + ' frames: ';
  const moved = Math.abs(c.planned.brightnessEV - c.before.brightnessEV) >= 0.01;
  if (c.measured?.brightnessEV != null) return head + ev(c.before.brightnessEV) + ' apart before → ' + ev(c.measured.brightnessEV) + ' measured after applying';
  // Wider only when a frame was left for the photographer while its neighbours were corrected.
  const wider = c.planned.brightnessEV > c.before.brightnessEV + 0.05 ? ' (wider until the photos left for you are adjusted)' : '';
  return moved ? head + ev(c.before.brightnessEV) + ' apart → ' + ev(c.planned.brightnessEV) + ' planned' + wider
    : head + ev(c.before.brightnessEV) + ' apart, unchanged by this plan';
}
