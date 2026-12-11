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
