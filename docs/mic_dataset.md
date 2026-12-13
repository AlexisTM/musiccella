# Mic detection: dataset benchmark

How the polyphonic mic detector (`packages/audio_io/lib/src/mic/note_detector.dart`, design 7.3) is measured on real piano recordings, and how to tune it. Read this before changing any threshold in `NoteDetectorTuning`, the onset detector or the salience code in `src/dsp.c`.

## Dataset

- **MAPS** (MIDI Aligned Piano Sounds, Emiya, Bertin, Badeau), Zenodo record 18160555.
- Two sets, both a Yamaha Disklavier, so labels are exact (about 10 ms):
  - `ENSTDkAm`: room mics, the closest to a phone on a music stand.
  - `ENSTDkCl`: close mics, to tell room effects from detector faults.
- 3999 recordings per set: `ISOL` (isolated notes, repeats `RE`, staccato `ST`, trills `TR1`/`TR2`, chromatic runs `CH`, long `LG`, normal `NO`, each with and without pedal), `RAND` (random chords of 2 to 7 notes), `UCHO` (usual chords), `MUS` (30 full pieces).
- Licence CC BY-NC-SA: testing only. Never commit it, never ship it, never put it in app assets.
- Location: `~/datasets/maps` (override with `MAPS_DIR`). Fetch and checksum with `packages/audio_io/tool/fetch_maps.sh [dir]` (5.3 GB download, 12 GB unpacked).

## What runs

| File | Role |
|---|---|
| `test/support/maps.dart` | wav and label reading, category from the file name |
| `test/support/mic_bench.dart` | scoring (`benchAudio`), MAPS item runner, `MIC_TUNE` parsing, phone speaker simulation, app accompaniment loop |
| `test/mic_dataset_test.dart` | tag `dataset`, skipped by default; runs every item in an isolate pool and prints the table |
| `test/mic_scenarios_test.dart` | always runs; the same scoring on the bundled piano SoundFont: chords, fast repeats, melody over a held chord, legato, the app's own sound with and without the reference |

How the detector is fed, as in the app:
- 10 ms blocks at the file's sample rate (MAPS is 44.1 kHz, the detector takes any rate).
- Before each block the expected set is every label sounding then, from 30 ms before its onset until its offset (tempo mode).
- Labels are first shifted by the constant offset that best lines them up with detected onsets (MAPS warns of Disklavier offsets; the median shift is about 2 ms).

## Metrics

Per category and per set (`| ALL`):

| Column | Meaning |
|---|---|
| recall | labelled notes found with the right pitch, certainty `certain`, within 50 ms |
| prec | found notes over all `certain` outputs; extras are re-detections and notes at the wrong time |
| noOnset | missed notes with no strong onset within 50 ms (an onset problem) |
| noVerify | missed notes that had an onset (a verification problem) |
| wrongs | guessed or unpitched outputs while every played note was expected: wrong notes the player would see without having played one |
| falseAcc | second pass, where each note is replaced by a near miss (+1, -1, +12, -12 in turn) that is expected instead: share of those wrong notes accepted |
| caught | second pass: share of those wrong notes the player is told are wrong |
| err ms | mean onset time error of the hits |
| lat ms, med ms, p90 ms, p95 ms | delay from each hit's labelled strike to the end of the 10 ms block it came out of (mean, median, 90% and 95% of hits): what the player waits for a verdict, mic latency of the device excluded |
| xRT | how many times faster than real time the detector ran (one isolate per core, so compare runs, not devices) |
| unjudged | (scenarios) outputs marked `ambiguous` over the app's own sound |

## Commands

Run from `packages/audio_io`.

- Full benchmark: `flutter test test/mic_dataset_test.dart --tags dataset --run-skipped`
- Environment:
  - `MAPS_SETS=ENSTDkAm` one set; `MAPS_ONLY='RAND|UCHO'` regex on the category; `MAPS_LIMIT=10` files per category, evenly picked (pieces dominate the run time).
  - `MIC_BENCH_OUT=path.json` report (default `build/mic_bench/latest.json`); `MIC_BENCH_BASE=old.json` prints deltas against it. Compare only reports made with the same `MAPS_LIMIT` and filter.
  - `MIC_RESPONSE=fast|medium|slow` runs a `MicResponse` preset (latency budget and analysis); without it the plain `NoteDetectorTuning` and `SalienceSettings.standard` run.
  - `MIC_TUNE='neighbour=1.1,weakOnsetDb=3'` overrides `NoteDetectorTuning` fields over the preset, without recompiling (durations in ms: `expectedLeadMs`, `minRepeatMs`, `maxLatencyMs`).
  - `MIC_SAL='tail=0.1,tailMs=10,cycles=40,hop=256,harm=30,maxHz=8000,res=2'` overrides `SalienceSettings` (window fall as a share or, when above 0, as a time in ms for every window, periods per window, hop at 48 kHz, partials per comb, highest partial, FFT sizes).
  - `MIC_BENCH_LOG=1` prints every miss, extra, wrong output and accepted near miss with its time; filter with `MAPS_ONLY` and a small `MAPS_LIMIT`.
  - `MAPS_APP=1` mixes a looped app accompaniment and metronome into every recording through the simulated phone speaker (bass cut at 300 Hz, 3 ms flight, three early reflections) and passes the clean render as the reference, as `MicStream` does.
- Timing: chords only at `MAPS_LIMIT=10` take about 1 minute; everything at `MAPS_LIMIT=10` about 10 minutes on 16 cores.

Tuning workflow:
1. Reproduce on a small filter with `MIC_BENCH_LOG=1` and read what fails.
2. Sweep with `MIC_TUNE` on that filter, then confirm on all categories, both sets.
3. A change must not raise `falseAcc` or `wrongs` above the baseline: accepting a wrong note teaches the player something false, and calling a right one wrong is worse. Check `lat ms` and `p95 ms` against the mode's budget.
4. For a baseline of older code, check it out in a git worktree, copy the four test files above in, and run there.

## Results

Baseline is commit `f031cbe` (before this work). All runs `MAPS_LIMIT=10`.

### Response modes on chords

`RAND` and `UCHO`, 100 recordings per set, on the code of this commit (fast with `partialEvidence` 0.3 measured separately below):

| Mode | Set | recall | prec | F1 | falseAcc | wrongs | lat ms |
|---|---|---|---|---|---|---|---|
| baseline | room | 50.5 | 97.6 | 66.6 | 6.9 | 1.5 | not measured |
| fast | room | 46.8 | 91.4 | 61.9 | 3.6 | 3.4 | 78 |
| medium | room | 54.4 | 92.1 | 68.4 | 3.3 | 1.7 | 123 |
| slow | room | 67.1 | 95.5 | 78.8 | 6.4 | 0.7 | 134 |
| baseline | close | 47.6 | 90.3 | 62.3 | 8.4 | 2.9 | not measured |
| fast | close | 39.5 | 87.6 | 54.5 | 6.3 | 7.1 | 78 |
| medium | close | 47.6 | 83.3 | 60.6 | 3.9 | 1.2 | 120 |
| slow | close | 54.4 | 78.8 | 64.4 | 5.2 | 0.0 | 134 |

Chord recall against the budget, recent windows, room / close: 100 ms 46.8 / 39.3, 120 ms 51.0 / 44.6, 140 ms and over (first look capped at 0.6 of the 170 ms window) 54.4 / 47.6; the late look of `slow` adds 13 and 7 points. Low notes in chords set this: their low partials need about 170 ms to separate semitones.

`partialEvidence` in fast (chords, repeats, staccato and normal notes; room / close): 0 gives wrongs 3.5 / 13.1 and caught 71 / 74; 0.3 gives 0.3 / 4.5 and 18 / 20, the drop being whole wrong chords a semitone or octave off, which then get no verdict and do not advance. Recall and precision unchanged. Fast ships with 0.3.

A guess equal to an expected pitch is no longer a wrong verdict: close-mic repeats wrongs 25.3 to 14.7, with pedal 16.0 to 6.7, staccato 20 to 0.

### Window fall as a time

`tailMs` gives every window the same fall instead of a tenth of its length (4.6, 9.3 and 18.6 ms at 44.1 kHz). All categories, precision / recall, room then close:

| Mode | tail 0.1 | 10 ms | 20 ms | 30 ms |
|---|---|---|---|---|
| fast | 86.0 / 36.4, 84.2 / 46.5 | 86.6 / 37.0, 85.0 / 47.2 | 86.6 / 36.8, 85.0 / 47.3 | 86.1 / 36.0, 84.6 / 46.8 |
| medium | 79.9 / 37.0, 77.0 / 44.5 | 80.4 / 37.4, 77.4 / 44.8 | | |
| slow | 78.5 / 38.4, 71.5 / 48.1 | 78.9 / 38.7, 71.5 / 48.3 | | |

50 ms loses 3 to 7 points of chord precision and recall. `falseAcc` and `wrongs` stay within 0.1 of the share. `recent` is now 10 ms. With the app's sound mixed in (`MAPS_APP=1`, fast, no pieces) precision goes 90.0 to 90.8 and 86.8 to 87.3.

A shorter budget on top of it (fast, `maxLatencyMs`, isolated notes, room / close): 100 ms recall 85 / 85 at a median of 78 ms; 80 ms 75 / 65 at 59 ms; 65 ms 60 / 58 at 45 ms. Precision drops 4 points in the room and 8 close at 65 ms; the notes are lost because their partials are read from windows that 36 ms of sound does not fill. The fall does not change this.

### Rise after the strike

Four changes to how the rise compares the frames around a strike (`NoteDetectorTuning.complexRise`, `onsetWindow`, `reassign`, `SalienceSettings.optimalWindow`), one at a time against the code with all four off (`13e9b5e`). All categories, room / close:

| Change | Mode | prec | recall | F1 | wrongs | falseAcc |
|---|---|---|---|---|---|---|
| none | fast | 86.6 / 85.0 | 37.0 / 47.2 | 51.9 / 60.7 | 0.3 / 0.5 | 3.5 / 5.2 |
| complex | fast | 83.8 / 82.3 | 38.6 / 48.6 | 52.8 / 61.1 | 0.3 / 0.5 | 3.7 / 5.4 |
| onset window | fast | 83.1 / 82.2 | 34.5 / 45.0 | 48.8 / 58.2 | 0.4 / 0.5 | 3.0 / 4.9 |
| reassign | fast | 87.0 / 85.6 | 36.8 / 46.9 | 51.7 / 60.6 | 0.3 / 0.5 | 3.3 / 4.8 |
| optimal window | fast | 82.3 / 78.5 | 31.1 / 41.6 | 45.1 / 54.4 | 0.3 / 0.5 | 3.5 / 5.7 |
| none | default | 82.9 / 79.0 | 31.8 / 42.2 | 46.0 / 55.0 | 0.7 / 1.7 | 3.4 / 5.5 |
| complex | default | 81.5 / 76.7 | 33.3 / 43.4 | 47.2 / 55.4 | 0.7 / 1.7 | 3.6 / 5.6 |
| complex + onset window | default | 69.9 / 68.0 | 35.1 / 44.7 | 46.7 / 54.0 | 0.8 / 1.9 | 3.3 / 5.0 |
| reassign | default | 83.3 / 79.7 | 31.7 / 42.1 | 45.9 / 55.1 | 0.7 / 1.7 | 3.4 / 5.3 |
| all three | default | 71.3 / 69.2 | 40.3 / 49.9 | 51.5 / 58.0 | 0.6 / 1.3 | 4.3 / 5.5 |

Reassignment is on by default: precision up in both modes, wrongs unchanged, `falseAcc` down. The others stay off.

- Reassigned frequencies read a partial only from bins whose own frequency (window and window-derivative spectra) is within half a semitone of it, and only where the window resolves the pitch's partials (f0 at least two bins). With the comb's own 25 to 45 cent tolerance, true partials of bass notes were rejected and combs a twelfth up won. On synthetic A0 / A#0 tones it decides at 60 ms where the plain comb picks E1 for both; 40 ms is too short in any mode (a 40 ms window's main lobe is wider than A0's 27.5 Hz partial spacing).
- The complex rise carries the frame before the strike forward by each bin's phase advance (two hops must agree, refined over 4 and 8) and takes the difference, scaled down to the after frame's level so decay cancels. Taken as is, precision fell 17 to 20 points: unison strings beat, so their phase is not linear over the 5 to 10 hops bridged. Now each bin's prediction is backtested over 4 hops before the strike and that error, doubled and scaled to the span, is its floor: the complex rise counts only above it, the magnitude rise otherwise. Floor multipliers 1, 2, 4, 8 slide between that loss and the baseline (fast precision 82.3 / 80.4 at 1, 85.8 / 84.2 at 8) and never beat it. It does what it was for on repeats (close: recall +2.7, with pedal +3.4, `falseAcc` 4.4 to 3.7) but costs loud chords (precision 92.5 to 87.5) and pedalled single notes.
- The onset window synthesises the sound before the onset as decaying sinusoids (the before frame's peaks, frequency from the phase advance, amplitude and phase through the window's response) and windows only what is left from the onset on, with a 10 ms rise. On synthetic tones it removes a held note entirely; on MAPS the extra rises from the rest of the old sound cost more than the new sound gains.
- The optimal window (most main-lobe energy for the same 10 ms fall, eigenvector over a cosine basis) concentrates a steady tone at least as well as sin² (unit test) but loses 4 to 6 points of precision and recall in fast. It does nothing in default mode, whose windows are Hann.

### AI detection deadline

`MicDetection.ai` (the JIT-MPE network decides where at least two pitches are expected, the comb elsewhere) at each deadline the app offers, fast mode with reassignment on, all categories, room / close. The comb's budget is `max(deadline, 100 ms)`.

| Deadline | prec | recall | F1 | wrongs | falseAcc | lat ms |
|---|---|---|---|---|---|---|
| Standard | 87.0 / 85.6 | 36.8 / 46.9 | 51.7 / 60.6 | 0.3 / 0.5 | 3.3 / 4.8 | 84 / 83 |
| 20 ms | 85.4 / 85.9 | 27.8 / 23.5 | 41.9 / 36.9 | 0.3 / 0.5 | 2.5 / 2.1 | 83 / 71 |
| 40 ms | 87.0 / 90.0 | 31.7 / 35.3 | 46.5 / 50.7 | 0.3 / 0.5 | 2.5 / 2.1 | 77 / 61 |
| 60 ms | 88.1 / 91.8 | 34.9 / 43.5 | 50.0 / 59.0 | 0.3 / 0.5 | 2.6 / 2.3 | 77 / 66 |
| 80 ms | 88.8 / 92.2 | 37.4 / 48.1 | 52.7 / 63.2 | 0.3 / 0.5 | 2.6 / 2.3 | 81 / 76 |
| 100 ms | 89.0 / 91.4 | 38.6 / 49.4 | 53.8 / 64.1 | 0.3 / 0.4 | 2.6 / 2.4 | 87 / 88 |
| 120 ms | 86.6 / 87.4 | 39.5 / 48.2 | 54.3 / 62.1 | 0.5 / 0.5 | 2.6 / 2.1 | 106 / 107 |
| 140 ms | 82.9 / 82.8 | 38.0 / 45.1 | 52.1 / 58.4 | 0.4 / 0.6 | 2.4 / 2.0 | 125 / 126 |

100 ms is the default: the best F1 and recall, precision within a point of the best. 80 ms answers 6 to 12 ms sooner for about a point of F1. Below 60 ms the network has heard too little of a chord: at 40 ms two-note chords fall to 20 to 30% recall, so a short deadline trades chords for speed. Over 100 ms precision falls: the comb's later look takes notes the network left out.

### What did not help

Measured and dropped, so not to retry blindly:
- With the 10 ms fall: `neighbour` 1.1 (chord `falseAcc` 3.3 to 6.7 and 6.3 to 8.1) or 1.3 (chord recall down 6 points), `relativeRise` 0.25 or 0.35 (under 1 point of precision for up to 2.7 of chord recall), ending the frame before the strike 5 or 10 ms earlier (chord precision down 1.7 in the room), a fall capped at the look's reach under a 70 ms budget (no change).
- More analysis at the same latency: partials to 10 kHz, 40 harmonics, a fourth 341 ms window, all together: F1 down 1 to 18 points (thresholds are tuned for a 20 partial comb); hop 256 alone: under 1 point for half the speed. No compute-based quality setting.
- Shorter windows per partial (`cycles` 40, 34, 25) under the 100 ms budget: no gain or worse.
- Following each expected pitch's comb between onsets to catch notes with no onset: precision on pieces 78 to 55 for 3 points of recall.
- On pieces, `weakFreshness`, `weakOnsetDb`, `strongOnsetDb`, `strongFreshness`: at most 1.8 points of F1 either way.
- Relative check against the strongest pitch with odd partials only (ignoring sub-octave ghost combs): no change.

### Earlier milestones

All categories before the latency budget (old 102 ms look plus a 170 ms late look), room / close: baseline F1 12.2 / 23.9, recall 6.5 / 13.8; new code F1 51.6 / 56.6, recall 38.6 / 46.2. What each change bought:
- Expected history: staccato from 0% to 92 to 100%.
- Two-tier onsets: pieces recall from 5 to 14% to 38 to 46%; repeats and trills +20 to +40 points.
- Weak onsets dropped near strong ones: chord precision 76 to 96% (room), time error 9 to 1.2 ms.
- Rival test above the attack noise, other expected notes left out across the rival's bins: synthetic chords 83% to 100%.
- `neighbour` 1.2: the highest chord recall that keeps false accepts at the baseline (0.9 gave 15%).
- Recent windows (`tail` 0.1): chord F1 +3 in every mode, room repeats wrongs 12.7 to 0.7.

Open:
- Pieces: soft accompaniment notes under a melody remain the largest miss (noOnset 30 to 60%).
- Close-mic repeats still show 7 to 15% wrong verdicts in fast.
- The app's own sound is measured through a simulated speaker only (`MAPS_APP=1`); a recording from a real phone would replace the simulation.

## Cost on device

Galaxy Tab S3 (SM-T820, Snapdragon 820, 4 cores), /e/OS on Android 13, profile build, plugged in.

### Standard method, native

`packages/audio_io/tool/std_bench.sh` runs the C side of the Standard detector over 60 s of audio, on the host and on the connected device. Before is the radix-2 FFT, after is PFFFT with magnitudes only up to the highest bin each resolution reads and one onset analysis for both tiers:

| per 10 ms block | before | after |
|---|---|---|
| salience | 269 us | 91 us |
| onsets | 60 us | 21 us |
| rise, per strike | 373 us | 244 us |
| share of one core | 3.35% | 1.16% |

The MAPS report is bit-identical before and after.

### Detector per block, bench phase

The whole detector (Dart and C) fed recorded audio as fast as it runs, `app/tool/mic_perf.sh` bench phase:

| mode | median | real time |
|---|---|---|
| Standard, radix-2 | 369 us | 25.8x |
| Standard, PFFFT | 119 us | 67.7x |
| AI on the CPU | 3.5 ms | 4.2x |

The network alone takes 2.8 ms per 20 ms hop on the CPU (3.8 ms with the front-end). LiteRT on the GPU (OpenGL, the whole graph delegated, logits within 6.7e-6) takes 14.1 ms, so calibration keeps the CPU. Our own OpenGL ES 3.1 compute step (`MultiPitchBackend.gles`, logits within 7.6e-6) is close: 3.3 ms per hop in calibration against 2.8 on the CPU, 4.0 ms with the front-end against 3.4, and 3.5 ms per detector block against 3.1. Paced at one hop per 20 ms it uses 16% of a core against 45% for the CPU step, at 10.6 ms wall against 9.3, with the Adreno held at 133 MHz. QNN does not open: the 820's Hexagon (V60) is older than the delegate supports.

### Sustained, real time

Ten minutes per mode with the engine playing and the mic open, screen awake throughout (sampled every 30 s), wake lock held. Android's power estimate is useless on this ROM (its power profile has no CPU figures), so cost is CPU time of the app process against an idle baseline with the same engine and mic but no detection.

| mode | app CPU, one core | detection over idle | per block median / p95 / max | ticks over 20 ms | xruns | SoC temp |
|---|---|---|---|---|---|---|
| idle | 31.6% | | 2 us / 5 us / 1.9 ms | 29 | 0 | 33 to 34 C |
| Standard | 39.4% | 7.8% | 0.62 / 1.56 / 10.2 ms | 23 | 0 | 32 to 34 C |
| AI, CPU | 59.7% | 28.1% | 3.3 / 8.6 / 17.7 ms | 21 | 0 | 35 to 39 C |

- Per block times are higher than on the bench because the governor keeps the cores at low clocks under this light load. Detection runs on an isolate of its own, off the audio thread and off the UI isolate, so a slow block delays a verdict, not the sound or a frame: no xrun in any mode.
- The table above was measured while `MicStream` still polled on the UI isolate. With the worker isolate, one minute per mode on the same tablet, before and after: a 10 ms timer on the UI isolate fires with gaps of p95 12.2 / p99 13.9 ms before and 10.9 / 11.7 ms after in Standard, and 15.7 / 17.4 ms before and 10.8 / 11.4 ms after with AI on the CPU. The UI thread's CPU goes from 35% to 16% of a core in Standard and from 43% to 13% with AI; the worker takes 13% and 36%. Per block on the worker: 0.80 / 2.1 / 12.6 ms (median / p95 / max) in Standard, 3.8 / 7.6 / 32 ms with AI. No xrun.
- Standard's 7.8% is mostly Dart (note logic, isolate messages); its C part is the 1.16% above.
- Ticks over 20 ms happen as often with no detection, so they come from scheduling, not from the detector.
- Temperatures are the hottest CPU sensor after the first minute (the first sample still carries the build's heat). The battery stayed at 25 to 30 C.

### Galaxy S23

Galaxy S23 (SM-S911B, Snapdragon 8 Gen 2, Adreno 740, Android 17), profile build, plugged in and unplugged in software for each session.

The sustained harness now runs the app's own pipeline: the engine plays chords, the mic hears them, `MicStream` takes the own sound out with the reference and detects. Idle is the engine and the harness without the mic. It also records CPU per thread. A failed first start of the output stream (the vendor HAL refuses the first start of a fresh MMAP stream, AAudio logs "stream was probably stolen") is retried with a new stream in `ai_engine_start`, and likewise for the mic.

Native Standard cost, `tool/std_bench.sh` (flat out, on a big core):

| per 10 ms block | alone | with reference |
|---|---|---|
| salience | 18.8 us | 40.8 us |
| onsets | 5.8 us | 9.5 us |
| rise, per strike | 75 us | 36 us |
| share of one core | 0.26% | 0.51% |

Detector per block, bench phase (flat out): Standard 26 us median; AI on the CPU 660 us, fp16 541 us, `gles` 1.6 ms, QNN 1.9 ms, LiteRT GPU 2.1 ms.

Paced at one block per 10 ms, as in use, the same native work costs 20 to 30 times more process CPU: the scheduler leaves it on a little core at a low clock. The salience push alone takes 544 us per block, 1171 us with the reference. The AI CPU step paced at one hop per 20 ms takes 7.4 to 12.3 ms wall and 7.7 to 11.2 ms CPU per hop against 0.67 ms flat out.

Baseline, ten minutes per mode, screen awake in every sample, no xrun:

| mode | app CPU, one core | detection over idle | per poll median / p95 | Android estimate, app without screen |
|---|---|---|---|---|
| idle | 11.6% | | | 2.90 mAh |
| Standard | 21.5% | 9.8% | 0.49 / 0.55 ms | 3.40 mAh |
| AI, `gles` | 43.5% | 31.9% | 1.3 / 6.2 ms | 4.70 mAh |
| AI, CPU | 51.2% | 39.6% | 1.4 / 6.2 ms | 5.00 mAh |

- This phone's power profile has CPU figures (per cluster and frequency), so Android's estimate is usable here; the screen's share is left out.
- The CPU of a mode moves by 2 to 3 points between sessions (idle measured 11.6, 13.7 and 14.4%), so compare modes measured in one session.
- simpleperf over a Standard session (user space only): Dart code (`libapp.so`) is 4% of the app's cycles, the Flutter engine and VM 12%, `libaudio_io.so` 23% (mostly PFFFT and the salience push), the two AAudio threads 37%.

Changes kept, each with results identical (MAPS report and the std_bench checksum unchanged):
- The salience keeps its sample window in a buffer twice as long and slides through it instead of moving 8192 samples at every push: 1.2 us less per block with the reference.
- `MicStream` hands the native buffers' views to the detector instead of copying them into new lists every poll.
- `gles` submits its commands once per hop, at the read, instead of after three of its passes (kept on the Adreno 5xx, where that was measured to help). Paced: 1.6 ms CPU per hop instead of 2.2, wall 3.3 instead of 3.6 ms.
- After those, AI on `gles` measured 27.2% over idle (five minutes) against 31.9%.

Salience on the GPU, tried and dropped. An OpenGL ES 3.1 path ran each salience frame on the GPU with everything resident (sample rings, own-sound model, 64 frames of magnitudes, own share and comb): per frame one upload of the hop, three dispatches, one flush, no readback; a frame was read back only when a strike's analysis read it. Results matched: MAPS (`MAPS_LIMIT=10`, fast, both sets) gave the same counts on all 52 rows on the host's Intel UHD 630 and on its NVIDIA GPU, and comb scores stayed within 1e-5 of each frame's largest on the Adreno 740 (with the reference it first gave garbage there: a BufferSubData into a buffer the GPU is still using ghosts it on that driver, losing what the GPU wrote beside the rings, so the rings needed a buffer of their own).
- Floor first: on the S23, one dispatch with a flush costs about 380 us of process CPU per frame, a synchronous readback 150 us more, an unflushed dispatch 15 to 90 us.
- Native bench paced at 10 ms (`sal_gpu_bench`, reading every frame back): 744 to 849 us of CPU per block on the GPU against 1162 to 1438 on the CPU with the reference, 650 to 661 against 727 to 737 without; a strike cost 2.3 to 2.6 ms against 1.2 to 1.7.
- In the app (five-minute sessions, two pairs in opposite order): Standard on the GPU 24.7% and 23.8% of a core, on the CPU 22.6% and 25.3%. The second session of each pair was 1.5 to 2 points lower whichever path ran, so no gain shows; the per poll p95 was 2.6 ms against 0.56 in the first pair and 0.23 against 0.72 in the second. AI on `gles` with the salience on the GPU measured 34.6% over idle and reached 61 C.
- With no measured gain in use, the code was removed, as decided beforehand. The paced bench's gain does not survive the app, where the GPU also draws the UI.
- The onset detector (256-point FFT every 128 samples, 5.8 us a block flat out) costs less than one dispatch, so it stayed on the CPU.

Dart side: nothing worth moving. Dart code is 4% of the app's cycles in a Standard session, and the detector per block on the bench is 26 us against 24 us of native work.

### Processor setting

The AI tile has a "Processor" choice, stored as `micMpeBackend`: Automatic (fastest median per hop, 10 ms runtime budget), Battery saver (least process CPU time per hop among backends whose paced p95 fits 15 ms), or any backend that runs here (15 ms budget). Automatic and Battery saver only take backends within parity (1e-3 of the CPU step's logits). The player may pick an approximate one, such as the NPU or the fp16 CPU step, labelled "(fp16, approximate)"; only a sanity gate applies to those (0.2, far below a broken backend such as the Adreno bitfieldReverse bug, which put logits about 48 off). The NPU is offered only once its module is installed. Unset means the GPU step (`gles`) for now, Automatic where it is missing or broken. A fixed backend that is missing or broken reads as Automatic. Any backend over its budget at run time still hands over to the CPU step.

Calibration runs 60 hops paced at one per 20 ms, so a GPU sees the duty cycle it gets in use, and measures process CPU time from each hop's start to the next one's (`cpu_us`): a GPU backend's driver threads count, and so does whatever else the process does in those 20 ms, so the figures carry an offset of 1 to 2 ms and compare only with each other. A store from before `cpu_us` is measured again; changing the setting re-picks from the saved results.

Galaxy S23 (SM-S911B, Snapdragon 8 Gen 2, Android 17), paced calibration, two runs (before and after the manifest declared `libOpenCL.so` and `libcdsprpc.so`):

| backend | parity | wall median / p95 | CPU per hop | flat out, with front-end |
|---|---|---|---|---|
| cpu | 0 | 5.0 / 5.2 ms; 1.6 / 5.2 ms | 6.3 ms; 4.0 ms | 0.68 ms |
| cpuFp16 | 1.4e-2 (fails) | 3.7 / 3.9 ms | 4.8 ms | 0.56 ms |
| gles | 6.7e-6 | 2.1 / 2.8 ms; 2.1 / 3.0 ms | 2.5 ms; 2.9 ms | 2.2 ms |
| liteRtGpu, OpenGL | 6.7e-6 | 16.0 / 17.5 ms | 10.2 ms | falls back to the CPU |
| liteRtGpu, OpenCL | 6.7e-6 | 7.6 / 9.1 ms | 11.5 ms | 5.0 ms |
| liteRtQnn (HTP, V73) | 6.1e-2 (fails) | 2.5 / 3.2 ms | 2.3 ms | 2.8 ms |

- The CPU step paced is 2 to 7 times slower than flat out and swings between runs: between hops the scheduler moves it to a little core or lowers the clock. Automatic therefore picked `gles` in one run and `cpu` in the other. Unset and Battery saver picked `gles` in both.
- Without the manifest entries QNN cannot reach the DSP (`Failed to load skel, error: 4000`) and LiteRT refuses the vendor OpenCL library and falls back to OpenGL.
- QNN's HTP runs in fp16 here: 6e-2 from the CPU step's logits, outside the 1e-3 tolerance, like the NEON fp16 step.
- Tab S3: `gles` passes parity (7.6e-6), so unset runs it there too; paced, the GPU worker measured 10.6 ms wall and 16% of a core against 9.3 ms and 45% for the CPU step.

Rerun: `packages/audio_io/tool/std_bench.sh` for the native cost, alone and with a reference (its checksum covers every comb score and rise); `app/tool/mic_perf.sh [minutes, 5 in the S23 sessions] "[modes]"` (modes `idle`, `standard`, `ai-cpu`, `ai-<backend>`, `""` for the bench alone; `SKIP_BENCH=1` skips the bench phase; `MPE_PREF=auto|battery|<backend>` calibrates as that setting would, into `bench-<pref>.json`, and every bench reports what each setting picks) for the rest, reports in `app/build/mic_perf/`.

## Live input gain

The benchmark feeds `NoteDetector` the files directly, at studio level. A phone on the unprocessed input preset captures 20 to 30 dB lower, under the fixed gates (onset at -60 dBFS, tuner and one-note tracker at -55 dBFS), so a player had to sit next to the mic. `MicStream` now runs `InputGain` before everything else: it lifts the room's noise floor to -66 dBFS (0 to +30 dB), climbs at most 1 dB/s so no rise reads as a strike, and drops at once to keep peaks under 0.9. Own-sound levels are stored as captured and scaled by the gain in effect. Detector thresholds are unchanged; a loud input (the Linux laptop, floor above -66 dBFS) gets 0 dB.

The player can fix the gain by hand (0 to +30 dB, `micInputGain`) in the setup's microphone check, which shows what it hears while they set it.

## What the app offers

From the tables above: Fast (`MicResponse.fast`, 78 ms median, 100 ms cap) and Chords (`slow`, 134 ms median, 200 ms cap); `medium` answers within 15 ms of `slow` and hears 13 fewer points of chords in the room, so the app no longer offers it and reads a stored `medium` as Chords. AI always runs at its 100 ms deadline over the fast comb: shorter lost chords, longer let wrong notes in. Notes are stamped at the strike, so none of these moves timing verdicts; they change how soon the app reacts.
