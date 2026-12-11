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
| err ms | mean onset time error of the hits |
| unjudged | (scenarios) outputs marked `ambiguous` over the app's own sound |

## Commands

Run from `packages/audio_io`.

- Full benchmark: `flutter test test/mic_dataset_test.dart --tags dataset --run-skipped`
- Environment:
  - `MAPS_SETS=ENSTDkAm` one set; `MAPS_ONLY='RAND|UCHO'` regex on the category; `MAPS_LIMIT=10` files per category, evenly picked (pieces dominate the run time).
  - `MIC_BENCH_OUT=path.json` report (default `build/mic_bench/latest.json`); `MIC_BENCH_BASE=old.json` prints deltas against it. Compare only reports made with the same `MAPS_LIMIT` and filter.
  - `MIC_TUNE='neighbour=1.1,weakOnsetDb=3'` overrides `NoteDetectorTuning` fields without recompiling (durations in ms: `expectedLeadMs`, `minRepeatMs`; `lookAgain=0` turns the late look off).
  - `MIC_BENCH_LOG=1` prints every miss, extra, wrong output and accepted near miss with its time; filter with `MAPS_ONLY` and a small `MAPS_LIMIT`.
  - `MAPS_APP=1` mixes a looped app accompaniment and metronome into every recording through the simulated phone speaker (bass cut at 300 Hz, 3 ms flight, three early reflections) and passes the clean render as the reference, as `MicStream` does.
- Timing: chords only at `MAPS_LIMIT=10` take about 1 minute; everything at `MAPS_LIMIT=10` about 10 minutes on 16 cores.

Tuning workflow:
1. Reproduce on a small filter with `MIC_BENCH_LOG=1` and read what fails.
2. Sweep with `MIC_TUNE` on that filter, then confirm on all categories, both sets.
3. A change must not raise `falseAcc` or `wrongs` above the baseline: accepting a wrong note teaches the player something false.
4. For a baseline of older code, check it out in a git worktree, copy the four test files above in, and run there.

## Results

Baseline is commit `f031cbe` (before this work).

All categories, `MAPS_LIMIT=10`, 239 recordings per set. The "intermediate" row is the new code before the late look, the weak onset guard and `neighbour` 1.2 were added; rerun for current numbers.

| Set | Code | recall | prec | F1 | noOnset | wrongs | falseAcc | err ms |
|---|---|---|---|---|---|---|---|---|
| ENSTDkAm | baseline | 6.5 | 97.0 | 12.2 | 89.0 | 1.3 | 0.5 | 5.8 |
| ENSTDkAm | intermediate | 38.6 | 77.8 | 51.6 | 55.3 | 0.8 | 5.0 | 11.5 |
| ENSTDkCl | baseline | 13.8 | 88.0 | 23.9 | 68.2 | 5.0 | 1.2 | 6.9 |
| ENSTDkCl | intermediate | 46.2 | 72.9 | 56.6 | 35.6 | 2.0 | 6.4 | 10.6 |

Chords (`RAND` and `UCHO`), `MAPS_LIMIT=10`, 100 recordings per set, current code:

| Set | Code | recall | prec | falseAcc | err ms |
|---|---|---|---|---|---|
| ENSTDkAm | baseline | 50.5 | 97.6 | 6.9 | |
| ENSTDkAm | current | 68.5 | 94.0 | 6.9 | 1.2 |
| ENSTDkCl | baseline | 47.6 | 90.3 | 8.4 | |
| ENSTDkCl | current | 56.8 | 78.7 | 8.1 | 1.3 |

`neighbour` sweep on the same chords (recall / falseAcc, room set): 0.9 gave 79.0 / 15.3, 1.05 gave 73.9 / 10.8, 1.1 gave 72.9 / 9.4, 1.2 gave 68.5 / 6.9, 1.5 gave 57.8 / 3.1. 1.2 is the highest recall that keeps false accepts at the baseline.

What each change bought, as measured:
- Expected history (onsets judged against pitches expected since 60 ms before them): staccato from 0% to 92 to 100%.
- Two-tier onsets (strong 9 dB judged in full, weak 4 dB only for expected pitches that verify and are freshly struck): pieces recall from 5 to 14% to 38 to 46%; repeats and trills +20 to +40 points.
- Weak onsets dropped from 120 ms before to 60 ms after a strong one (key noise ahead of the hammer): chord precision 76 to 96% (room), time error 9 to 1.2 ms.
- Late look (expected pitches a strong onset left open, re-judged once the 170 ms window is wholly past the strike; guesses wait for it): bass notes in chords, chord recall +7 to +9 points.
- Rival test on partials above the local attack noise, partials of other expected notes left out across the rival's whole comb bins: synthetic chords from 83% to 100%.

Open, as measured on the current code:
- Pieces: soft accompaniment notes under a melody are still the largest miss (noOnset 40 to 60%). Threshold knobs do not fix it: on `MUS`, `MAPS_LIMIT=3`, current code at 32.3 / 71.7 recall / prec (room) and 47.3 / 71.5 (close), every one of `weakFreshness` 0 or 0.4, `weakOnsetDb` 3, `strongOnsetDb` 7, `strongFreshness` 0.3 and their mixes moved F1 by at most 1.8 points, trading precision for recall. It needs a structural change, for example verifying expected pitches from the salience between onsets.
- Close-mic chords: precision 79% against 90% at baseline.
- App's own sound at the same pitch and instant (scenario "app plays the expected notes too"): those notes come out `ambiguous` (unjudged), never wrong, as design 7.3 asks.
