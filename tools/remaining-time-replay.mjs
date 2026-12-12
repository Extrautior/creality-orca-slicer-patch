#!/usr/bin/env node
// Remaining-time replay harness for Creality Hi / Klipper firmware.
//
// The Hi firmware reports printLeftTime ~= print_duration * (1 - p) / p, where p is the
// virtual_sdcard byte progress of the executing file (measured against live telemetry).
// This harness predicts what the Device page shows over a print and scores it against the
// true remaining time. It never talks to a printer.
//
//   node tools/remaining-time-replay.mjs gcode <file.gcode> [--speed 1.0] [--model bytes|hybrid] [--json]
//       Uses the slicer timeline embedded in the file (M73 R / ;TIME_ELAPSED: markers) as
//       ground truth, and the file's byte offsets as firmware progress. --speed scales real
//       execution (e.g. 0.8 = 20 % slower than estimated, like a lowered speed factor).
//   node tools/remaining-time-replay.mjs telemetry <ws-recording.jsonl> [--json]
//       Scores a passive WebSocket recording (lines {"t":ms,"d":"<json frame>"}) against the
//       observed completion time (state 1 -> 2).
//
// Metrics: worst under/over-estimate (minutes), mean absolute error (minutes and % of
// duration), minutes spent showing <= 1 min while more than 5 min actually remained
// ("zero while printing"), and the largest upward jump between consecutive samples.
import fs from 'node:fs';

export function parseTimeline(buffer) {
  const text = buffer.toString('latin1');
  const marks = [];
  let offset = 0, total = null, lastElapsed = 0, first = null;
  for (const line of text.split('\n')) {
    const lineBytes = Buffer.byteLength(line, 'latin1') + 1;
    if (line.startsWith(';TIME_ELAPSED:')) {
      lastElapsed = parseFloat(line.slice(14));
      marks.push({ offset, elapsed: lastElapsed });
    } else if (line.startsWith('M73 ')) {
      const r = /R(\d+)/.exec(line);
      if (r) marks.push({ offset, remainingMin: +r[1] });
    } else if (first === null && /^G[0-3] /.test(line)) {
      first = offset;
    }
    const m = /^; estimated printing time \(normal mode\) = (?:(\d+)d )?(?:(\d+)h )?(?:(\d+)m )?(\d+)s/.exec(line);
    if (m) total = (+m[1] || 0) * 86400 + (+m[2] || 0) * 3600 + (+m[3] || 0) * 60 + (+m[4] || 0);
    offset += lineBytes;
  }
  if (!total) throw new Error('no "estimated printing time (normal mode)" line');
  // Elapsed time at each marker: TIME_ELAPSED directly, M73 R as total - remaining.
  const points = [{ offset: 0, elapsed: 0 }];
  for (const mk of marks)
    points.push({ offset: mk.offset, elapsed: mk.elapsed ?? Math.max(0, total - mk.remainingMin * 60) });
  points.push({ offset, elapsed: total });
  points.sort((a, b) => a.offset - b.offset);
  // Keep the timeline monotonic (M73 rounding can step back a few seconds).
  for (let i = 1; i < points.length; i++) points[i].elapsed = Math.max(points[i].elapsed, points[i - 1].elapsed);
  return { size: offset, total, points, firstMove: first };
}

export function score(samples, durationS) {
  // samples: [{ t: seconds since start, shown: s, truth: s }]
  let worstUnder = 0, worstOver = 0, sumAbs = 0, n = 0, zeroWhile = 0, maxJump = 0;
  for (let i = 0; i < samples.length; i++) {
    const s = samples[i], err = s.shown - s.truth;
    worstUnder = Math.min(worstUnder, err); worstOver = Math.max(worstOver, err);
    sumAbs += Math.abs(err); n++;
    if (i > 0) {
      // The display holds the previous value until the next sample arrives.
      const prev = samples[i - 1];
      if (prev.shown <= 60 && prev.truth > 300) zeroWhile += s.t - prev.t;
      maxJump = Math.max(maxJump, s.shown - samples[i - 1].shown);
    }
  }
  const mae = n ? sumAbs / n : 0;
  return {
    worst_under_min: +(worstUnder / 60).toFixed(1), worst_over_min: +(worstOver / 60).toFixed(1),
    mean_abs_min: +(mae / 60).toFixed(1), mean_abs_pct: +(100 * mae / durationS).toFixed(1),
    zero_while_printing_min: +(zeroWhile / 60).toFixed(1), largest_jump_up_min: +(maxJump / 60).toFixed(1),
    samples: n,
  };
}

// Simulate the firmware display on the slicer timeline. Samples every `step` seconds of
// real time, skipping the start-up window where p is tiny and the firmware shows nothing.
// model 'bytes':  shown = elapsed * (1 - p) / p throughout (matches recorded telemetry).
// model 'hybrid': shown = header estimate - elapsed until that reaches zero, then the byte
//                 extrapolation (reported by firmware analysis; explains "0 then jump").
// The first skipStartFrac of real time is not scored (heating/first layer, p ~ 0).
export function replayGcode(timeline, { speed = 1, step = 30, skipStartFrac = 0.05, model = 'bytes' } = {}) {
  const { size, total, points } = timeline;
  const real = total / speed, samples = [];
  let j = 0;
  for (let t = step; t < real; t += step) {
    const slicerT = t * speed;
    while (j + 1 < points.length && points[j + 1].elapsed <= slicerT) j++;
    const a = points[j], b = points[Math.min(j + 1, points.length - 1)];
    const f = b.elapsed > a.elapsed ? (slicerT - a.elapsed) / (b.elapsed - a.elapsed) : 0;
    const p = (a.offset + f * (b.offset - a.offset)) / size;
    if (t < skipStartFrac * real || p <= 0) continue;
    const header = total - t;
    const shown = model === 'hybrid' && header > 0 ? header : Math.max(0, t * (1 - p) / p);
    samples.push({ t, shown, truth: real - t });
  }
  return score(samples, real);
}

export function replayTelemetry(lines) {
  const frames = [];
  for (const line of lines) {
    if (!line) continue;
    try {
      const o = JSON.parse(line), d = JSON.parse(o.d);
      if (Number.isFinite(o.t) && d && typeof d === 'object') frames.push({ t: o.t, d });
    } catch { /* partial or non-JSON frame */ }
  }
  const end = frames.find(f => f.d.state === 2)?.t;
  if (!end) throw new Error('recording has no completion (state 2)');
  const start = frames.find(f => 'printLeftTime' in f.d)?.t ?? frames[0].t;
  const samples = frames
    .filter(f => 'printLeftTime' in f.d && f.t < end)
    .map(f => ({ t: (f.t - start) / 1000, shown: f.d.printLeftTime, truth: (end - f.t) / 1000 }));
  return score(samples, (end - start) / 1000);
}

if (import.meta.url === `file://${process.argv[1].replace(/\\/g, '/')}` || process.argv[1]?.endsWith('remaining-time-replay.mjs')) {
  const [mode, path, ...rest] = process.argv.slice(2);
  const opt = n => { const i = rest.indexOf(n); return i >= 0 ? rest[i + 1] : undefined; };
  let result;
  if (mode === 'gcode') {
    const tl = parseTimeline(fs.readFileSync(path));
    result = { file_mb: +(tl.size / 1e6).toFixed(2), estimate_min: +(tl.total / 60).toFixed(1),
      ...replayGcode(tl, { speed: Number(opt('--speed') ?? 1), model: opt('--model') ?? 'bytes' }) };
  } else if (mode === 'telemetry') {
    result = replayTelemetry(fs.readFileSync(path, 'utf8').split('\n'));
  } else {
    console.error('usage: remaining-time-replay.mjs gcode <file> [--speed f] | telemetry <recording.jsonl>');
    process.exit(2);
  }
  console.log(rest.includes('--json') ? JSON.stringify(result) : result);
}
