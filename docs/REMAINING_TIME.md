# Creality Hi remaining-time accuracy

Symptom: the slicer estimate is too short, and the Device page's remaining time shows
a few minutes, reaches `00h 00m 00s` while the printer is still printing, then jumps
up by 20–30 minutes.

## Data flow

1. **Orca** estimates the job (GCodeProcessor, Klipper motion planner since 2.5) and
   writes `; estimated printing time (normal mode) = …`, `M73 P/R` lines, and, with
   this patch, `;TIME_ELAPSED:` at layer changes.
2. **Printer firmware** (Creality Klipper fork, `master-server`) parses the header
   into the file's `timeCost` (seconds). While printing it reports, on the Creality
   WebSocket (port 9999): `printJobTime` (= Klipper `print_stats.print_duration`,
   which excludes heating before the first extrusion and pauses), `printProgress`
   (file **byte** position, %) and `printLeftTime` (seconds). M73 is stored by Klipper
   but not used for `printLeftTime`.
3. **Device page** (Creality's web bundle in `resources/web/deviceMgr`) shows
   `printLeftTime` as received. It has no local countdown, and its formatter renders
   any value ≤ 0 as `00h 00m 00s`.

The page only displays what the firmware computes, so the page is not the place to
fix this. The firmware must not be modified. That leaves the G-code the slicer writes.

## Firmware behaviour (measured and inferred)

- Late in a print `printLeftTime` matches `print_duration × (1 − p) / p`, with `p` the
  byte progress. Measured on the 2026-12-11 Leuchtturm print: agreement within 13 s
  over its final 18 minutes (recorded passively; see the replay harness below).
- Earlier in a print, firmware analysis and other Hi owners' captures show
  `printLeftTime = timeCost − printJobTime`, a countdown of the slicer's estimate.
  The value also rescales immediately with the speed factor.
- The two together explain the symptom exactly. If the job runs longer than
  `timeCost`, the countdown reaches zero while printing continues. The firmware then
  falls back to byte extrapolation, which shows the real remainder: a sudden jump.

The symptom itself settles which mode is active when the zero appears. A pure byte
extrapolation never reaches zero before the end of a print: replaying COOKIES DE
NATAL and Leuchtturm under that model gives 0 minutes at zero. Only the countdown of
the header estimate does. Replaying the Leuchtturm G-code at its measured real
duration (+8.5 %) reproduces the report under the countdown model: the display
under-reads by up to 32 minutes, reaches zero, and jumps up by 31 minutes.

## Root cause

**The header estimate is too short**, and the firmware counts it down.

- In the printer history, every print since 2026-11-09 (Orca 2.5.0 + patch) took
  0.3–12.6 % longer than estimated (typically about +5 %), single and multicolor alike.
- Part of it is machine limits. The owner's printer preset, and the patch's optional
  *Creality Hi 0.4 nozzle - Extrautior* preset built from it, declare XY 500 mm/s,
  Z 30 mm/s and Z acceleration 1000 mm/s². The firmware runs at `max_velocity 300`
  (reported live as `velocityLimits: 300` during the 2026-12-11 print), and the
  printer's configuration sets `max_z_velocity 20` and `max_z_accel 500`. The G-code
  never raises them (0 `VELOCITY=` or `M203` commands), although it requests 500 mm/s
  travel 58,071 times in the Leuchtturm file. Orca 2.5's Klipper motion-planner
  estimator times those moves at 500 mm/s. Upstream's stock Hi profile already has
  the correct 300/20/500.
- The rest is a residual the slicer's motion model does not capture
  (see [Residual](#residual)).

Secondary: after the hand-over, the firmware extrapolates from byte progress, which
under-reads wherever the remaining file is sparse for its duration. The clearest case
is late CFS swaps, 105 s each with almost no bytes.

Not knowable at slicing time: pauses, runout and manual interventions. Klipper
excludes pauses from `print_duration`, but the wall-clock remaining time still grows.

## Fix

1. **Machine limits that match the firmware** in the optional Extrautior Hi preset:
   XY 300 mm/s, Z 20 mm/s, Z acceleration 500 mm/s². Re-slicing COOKIES DE NATAL
   both ways gives identical motion and command lines; only the timing comments and
   M73 progress lines change, so prints are not slowed. Owners using their own printer
   preset need to change the same four values themselves; the installer never edits
   user presets. (Raising the printer's `max_velocity` to 500 instead is a printer
   configuration change, left to the owner.)
2. **Progress alignment, opt-in** (printer option *Align file progress with print time
   (Creality)*, off by default). A final pass inserts comment lines
   (`;PROGRESS_ALIGNMENT…`, 128 bytes each) so byte position grows in proportion to
   estimated time. The firmware's byte phase then follows the slicer's timeline,
   corrected by the real elapsed time.
   - It cannot affect the countdown phase, which is what produces the zero. It only
     makes the value after the hand-over right, which matters most for multicolor
     prints with late swaps. On a single-color print the difference is small
     (COOKIES: post-hand-over jump 15.0 min aligned vs 11.7 min unaligned, against a
     true remainder of 15 min).
   - Files grow substantially: +70 % on COOKIES DE NATAL (25.3 → 43.0 MB), +82 % on a
     small two-color test cube. That is why it is off by default.
   - Padding is pure comments. Removing every `;PROGRESS_ALIGNMENT` line gives exactly
     the file exported with the option off, apart from the timestamp and the option's
     own config line (tested with the real binary).
   - The pass picks the smallest uniform rate (≤ 2.5×) that keeps the byte share from
     leading time by more than max(30 s, 0.5 % of the print) after a short warm-up.
     Long blocking operations (≥ 5 s, such as a CFS swap) are split: half the padding
     before the change command, half after.
   - It runs last, rebuilds the line map so the preview stays in sync, and is
     non-fatal: on any I/O error it logs a warning and keeps the unpadded export.

No multiplier is applied to the estimate, and legitimate increases are not
suppressed. The patch does not change the Device page: zero still means the
firmware's countdown is ≤ 0.

## Measurements

COOKIES DE NATAL (the owner's own Hi project, single color, 98 layers), re-sliced with
the built 2.5.3 patch. Recorded print time: 251.9 min (`print_duration`, 2026-12-06).

| Estimate | Minutes | Error vs actual | Countdown reaches 0 early by |
| --- | --- | --- | --- |
| Original export (Orca 2.5.0 patch, saved limits) | 231.0 | −20.9 min (−8.3 %) | ≈ 21 min |
| 2.5.3, saved limits 500/30/1000 | 231.2 | −20.7 min (−8.2 %) | ≈ 21 min |
| 2.5.3, firmware limits 300/20/500 | 236.9 | −15.0 min (−6.0 %) | ≈ 15 min |
| 2.5.3, firmware limits, arc fitting off | 238.2 | −13.7 min (−5.4 %) | — |

Byte-phase accuracy on the same file at its real duration (replay harness, scored
after the first 5 % of the print): mean absolute error 161 min (64 %) unaligned vs
5.2 min (2.0 %) aligned. That phase is only visible after the countdown hand-over,
because the firmware counts down first.

Leuchtturm (2026-12-11, 382.4 min estimated, 414.8 min actual, +8.5 %): of the
58,071 travel moves requested at 500 mm/s, the 300 mm/s cap alone accounts for at
least 7.3 minutes. The original project was not available to re-slice.

## Residual

After the limit correction, COOKIES DE NATAL still ran 15.0 min (6.0 %) longer than
estimated. This residual is **not explained yet**. Checked and ruled out:

- Arc fitting: slicing without arcs moves the estimate by only 1.3 min. Klipper splits
  G2/G3 into 1 mm segments (`resolution: 1.0` in Creality's Hi `printer.cfg`), and
  Orca times them about the same either way.
- Per-command stalls: in Creality's published Hi Klipper (`klippy/toolhead.py`),
  `SET_VELOCITY_LIMIT` and `M204` only update limits for the moves planned after them.
  They do not flush the motion queue or stop the toolhead. The same holds for the
  K1/K2 forks and mainline Klipper. Every one of the 39,175 such commands in this file
  is a real change; Orca already drops repeats.
- Layer-change work: no timelapse or custom layer G-code in this project.
- Acceleration smoothing: the Hi firmware ignores `MINIMUM_CRUISE_RATIO` but applies
  the matching `ACCEL_TO_DECEL` (half the acceleration, as Orca writes it), which is
  what the estimator assumes.

The next useful evidence is a passive recording of the toolhead's live velocity during
a print, aligned to the file position. Where real motion differs from the slicer's
timeline, it shows which features lose the time. Correcting the estimate before that
is understood would amount to a fudge factor, which this patch deliberately avoids.
Until then, expect estimates to remain a few percent short and the countdown to
reach zero shortly before the end of long prints.

## Tests

- `tests/test_progress_alignment.cpp`: planner on synthetic files. Late multicolor swaps
  (byte under-read before −34.4 min, after −0.6 to +2.0 min), single long swaps
  (theoretical floor), speed factors 0.8/1.25/1.5, unmodelled delays, growth cap,
  invalid inputs, header window.
- `tests/test_remaining_time_replay.mjs`: harness models and scoring. Zero while
  printing, sudden increases, pause/resume, stale telemetry gaps and reconnect,
  speed changes, malformed frames.
- `tests/test_gcode_export.py`: real exports. Padding is comment-only and disabled
  when the option is off; flush multipliers 0, 0.35, 0.5, 0.7, 1, 1.3, 1.5, 2; single-color.

## Replay harness

`tools/remaining-time-replay.mjs` never contacts a printer.

```powershell
node tools/remaining-time-replay.mjs gcode job.gcode --model hybrid --speed 0.92
node tools/remaining-time-replay.mjs telemetry recording.jsonl
```

`gcode` mode predicts the Device page over the file's own timeline (`--speed` < 1
means slower than estimated). `telemetry` mode scores a passive WebSocket recording
against its observed completion.

## Physical validation still required

Nothing here was validated by printing with the new build. On a Hi:

1. With the corrected limits, slice a long single-color job and note its estimate.
   Expect the print to end closer to it than before (COOKIES: −6 % instead of −8 %).
   The countdown should still reach zero only shortly before the end, then jump by
   roughly the remaining overrun.
2. Optionally, slice a multicolor job with late swaps with alignment on. After the
   countdown runs out, the value shown should match the real remainder instead of
   under-reading again.
3. If possible, record the printer's live velocity and file position passively during
   one print, to locate the residual.
