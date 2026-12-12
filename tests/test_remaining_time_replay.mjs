// Regression tests for tools/remaining-time-replay.mjs: firmware display models and scoring.
// Synthetic data only; no printer access.
import assert from 'node:assert/strict';
import { parseTimeline, replayGcode, replayTelemetry, score } from '../tools/remaining-time-replay.mjs';

const hms = s => `${Math.floor(s / 3600)}h ${Math.floor(s % 3600 / 60)}m ${s % 60}s`;

// A print of `layers` layers; each layer has `bytes(i)` bytes and takes `secs(i)` seconds.
function gcode(layers, bytes, secs, { padTo } = {}) {
  let t = 0, out = [];
  for (let i = 0; i < layers; i++) {
    out.push(`;TIME_ELAPSED:${t.toFixed(2)}`);
    out.push('G1 X1 Y1 E0.1 ;' + 'x'.repeat(Math.max(0, bytes(i) - 24)));
    if (padTo) { // emulate progress alignment: padding so this layer's bytes track its time
      const want = padTo * secs(i) - bytes(i);
      for (let k = 0; k < Math.floor(want / 128); k++) out.push(';PROGRESS_ALIGNMENT' + '.'.repeat(108));
    }
    t += secs(i);
  }
  out.push(`; estimated printing time (normal mode) = ${hms(Math.round(t))}`);
  return Buffer.from(out.join('\n') + '\n', 'latin1');
}

const uniform = () => 4000, slow = i => (i >= 360 ? 160 : 20); // late multicolor swaps
const base = gcode(400, uniform, slow);
const aligned = gcode(400, uniform, slow, { padTo: 400 });

// 1. Timeline parse.
const tl = parseTimeline(base);
assert.equal(tl.total, 360 * 20 + 40 * 160);
assert.ok(tl.points.every((p, i) => !i || p.elapsed >= tl.points[i - 1].elapsed), 'monotonic timeline');

// 2. Byte model: late slow layers make the unaligned file under-read badly; alignment fixes it.
const before = replayGcode(tl, { model: 'bytes' });
const after = replayGcode(parseTimeline(aligned), { model: 'bytes' });
assert.ok(before.worst_under_min < -30, `unaligned under-read ${before.worst_under_min}`);
assert.ok(after.worst_under_min > -2 && after.worst_over_min < 2, JSON.stringify(after));
assert.ok(after.largest_jump_up_min < 1, 'no sudden increase once aligned');

// 3. Speed change: print 20 % slower. Byte extrapolation self-corrects (uses real elapsed);
//    a header countdown cannot, so the hybrid model hits zero early and jumps.
const slowAligned = replayGcode(parseTimeline(aligned), { model: 'bytes', speed: 0.8 });
assert.ok(Math.abs(slowAligned.worst_under_min) < 3, JSON.stringify(slowAligned));
const hybridSlow = replayGcode(parseTimeline(aligned), { model: 'hybrid', speed: 0.8 });
assert.ok(hybridSlow.largest_jump_up_min > 20, 'header countdown jumps when the estimate is short');
assert.ok(hybridSlow.zero_while_printing_min >= 0);
const hybridExact = replayGcode(parseTimeline(aligned), { model: 'hybrid', speed: 1 });
assert.equal(hybridExact.largest_jump_up_min, 0, 'accurate estimate: no jump in either phase');

// 4. Scoring flags zero while printing and sudden increases.
const s = score([{ t: 0, shown: 600, truth: 1500 }, { t: 600, shown: 0, truth: 900 },
                 { t: 900, shown: 0, truth: 600 }, { t: 960, shown: 540, truth: 540 }], 1500);
assert.equal(s.zero_while_printing_min, 6); // held 0 from t=600 to t=960
assert.equal(s.largest_jump_up_min, 9);
assert.equal(s.worst_under_min, -15);

// 5. Telemetry replay: pause (printer value frozen), stale gap (no frames), completion.
const t0 = 1_800_000_000_000, frames = [];
const push = (sec, d) => frames.push(JSON.stringify({ t: t0 + sec * 1000, d: JSON.stringify(d) }));
// Print ends at 1800 s and includes a 5-min pause (600..900) the firmware cannot foresee.
push(0, { state: 1, printLeftTime: 1500 });
for (let sec = 60; sec <= 600; sec += 60) push(sec, { printLeftTime: 1500 - sec });   // 5 min short
for (let sec = 660; sec <= 900; sec += 60) push(sec, { printLeftTime: 900 });         // paused: frozen
// disconnect/stale: no frames 900..1200 while printing continues
for (let sec = 1200; sec <= 1740; sec += 60) push(sec, { printLeftTime: 1800 - sec });
push(1800, { state: 2, printLeftTime: 0 });
push(1800.5, '{ "partial'.slice(0, 5)); // malformed frame is ignored
const tr = replayTelemetry([...frames, 'not json', '']);
assert.equal(tr.zero_while_printing_min, 0);
assert.ok(tr.worst_under_min <= -5 && tr.worst_under_min >= -5.1, 'pause shows as a 5-min under-read');
assert.equal(tr.largest_jump_up_min, 0);
assert.throws(() => replayTelemetry([frames[1]]), /no completion/);

console.log('PASS: remaining-time replay (alignment, speed change, header countdown, pause, gaps, scoring).');
