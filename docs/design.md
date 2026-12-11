# Piano learning app: design

Flutter app (Android + iOS, tablet first, phone and Android TV supported) to learn piano through short exercises and songs, with any keyboard size, any mix of views, and any mix of input/output paths. Piano first, built so other instruments plug in later without a rewrite.

## 1. Goals and non-goals

Goals
- Short, game-like lessons in the style of Simply Piano: learn new notes at your own pace, timed drill, then a full song.
- Practice any imported piece with left hand, right hand or both.
- Work with a real piano (USB/BLE MIDI or microphone), with the on-screen keyboard only, or with no instrument at all (autoplay).
- Every view and every I/O path is an independent switch.
- Import symbolic music (MIDI, MusicXML, MuseScore, ABC), split per instrument.
- Offline by default. No account needed to practice.

Non-goals
- Engraving-quality page layout or printing. The staff view is a practice view, not a score editor.
- Video lessons and social features.
- Shipping copyrighted songs. Bundled content is original exercises and public domain pieces.

## 2. What we take from Simply Piano

| Simply Piano | Here |
|---|---|
| Course > lesson > short steps | Same tree: Course > Unit > Lesson > Step |
| New notes first, self paced | `wait` mode: the transport stops until the right keys are down |
| Timed drill, playhead crossing the staff | `tempo` mode with timing windows and a backing metronome/accompaniment |
| Lesson ends with a song ("boss") | Last step of each lesson is a real piece using only skills learned so far |
| 5 minute workouts | Generated from the user's weakest skills (see 9.4) |
| Mic or MIDI recognition | Both, plus touch keyboard and autoplay |
| One fixed screen layout | Composable layout (section 6) |
| Closed song catalogue | Open import pipeline (section 8) |

## 3. Core idea

Everything is a timeline of notes in one canonical `Score` model. Importers produce it, views draw it, the engine walks it, inputs are judged against it, outputs play it.

```
 files ─────────> Importers ──> Score ──┬──> Views (staff, falling, visualizer)
                                        │
 MIDI in ─┐                             ▼
 Mic ─────┼──> NoteInput stream ──> PracticeEngine ──> Feedback events
 Touch ───┤                             │
 Autoplay ┘                             ▼
                                 Outputs (synth, MIDI out, key lights)
```

The engine never knows where a note came from or where it goes. What each source and sink can actually do is described by capabilities (7.1), and a resolver (6.3) turns the user's switches into a config that is guaranteed to work.

## 4. Module layout

Pub workspace, pure Dart packages kept free of Flutter so they are unit testable and reusable.

| Package | Content | Depends on |
|---|---|---|
| `packages/score_model` | `Score`, performance and notation layers, tempo/meter/key maps | nothing |
| `packages/score_io` | Importers per format, quantizer, repeat unroller, hand splitter | score_model |
| `packages/practice_engine` | Transport, matcher, scoring, config resolver, exercise generator | score_model |
| `packages/instrument_kit` | `InstrumentProfile`, roles, range, calibration logic | score_model |
| `packages/midi_io` | Device discovery, timestamped MIDI in/out, key light drivers | platform APIs |
| `packages/audio_io` | Synth with frame-stamped scheduling, mic capture, pitch salience, latency measurement | native/FFI |
| `packages/notation_render` | Staff layout + painters (SMuFL font) | score_model, Flutter |
| `packages/vocab_lint` | Analyzer plugin enforcing the word rule below | analyzer |
| `app/` | Screens, state (Riverpod), persistence (drift), curriculum content | all |

A lint rule forbids the words piano, hand and keyboard in `score_model`, `score_io` and `practice_engine`. Piano specifics live in `instrument_kit` and the app.

## 5. Domain model

Shapes only.

### 5.1 Two layers, linked

A piece has two truths: what is written and what is heard. They are stored separately and linked by id.

- **Notation layer** (what the staff draws): `Part > Staff > Measure > Voice > Element`
  - `Element = Chord | Rest`, each with a notated duration (note value, dots, tuplet ratio)
  - `Chord { List<NoteHead> heads, bool grace, Set<Articulation>, BeamRole, TupletRef? }`
  - `NoteHead { id, Spelling spelling, TieRole tie, int? finger }`
  - `Direction { Tick at, kind: dynamic | pedal | text | tempoMark }` attached to a staff
  - `RepeatStructure`: repeat barlines, voltas, D.C., D.S., coda, fine
- **Performance layer** (what the engine, falling notes, synth and judging use): a flat list per part
  - `NoteEvent { id, int pitch, Tick start, Tick duration, int velocity, RoleId role, NoteHeadId? head, int pass, bool ornament }`
  - `ControlEvent { Tick at, kind: sustain | soft | sostenuto, value }`

Rules
- A `NoteEvent` covers a whole tied chain: three tied heads are one sounding note pointing at the first head.
- `pass` numbers the repetition, so the second time through a repeat has its own events with their own start times.
- Grace notes and written-out ornaments (trills, turns, mordents) get performance events marked `ornament`. They are always shown and sounded. Whether they are graded is the `judgeOrnaments` switch (6.3).
- `PlaybackOrder` is the list of measure ranges after unrolling `RepeatStructure`. The practice staff draws this unrolled order, written out, so the staff never jumps backwards and no repeat signs are needed on screen.

How each importer fills the layers

| Source | Notation layer | Performance layer |
|---|---|---|
| MusicXML, MuseScore, ABC | Read from the file | Derived: unroll repeats, merge ties, apply tempo and articulation lengths |
| MIDI | Built by `Quantizer` from the events | Read from the file, original timing kept untouched |

So for MIDI the falling notes show the performance as recorded while the staff shows the quantized reading, and each bar on screen still knows which staff note it belongs to.

### 5.2 Time

Stored in ticks. `TempoMap` converts ticks to seconds, and a session tempo scale (25% to 150%) is applied on top, so slowing down never touches the score.

### 5.3 Roles and selection

- `Role { id, label, colour }` is defined by the instrument profile. Piano defines `lh` and `rh`. Another instrument may define one role or different ones.
- `PracticeSelection { partId, Set<RoleId> played, Set<RoleId> accompanied, TickRange? loop }`

Role assignment for piano, in order:
1. MusicXML / MuseScore: staff 1 is `rh`, staff 2 is `lh`.
2. MIDI with two piano tracks or channels: higher average pitch is `rh`.
3. Single stream: `RoleSplitter` (score_io, instrument neutral) assigns by a moving split point; the piano profile passes a span limit of a tenth. A single stream one role can cover goes to the role of its clef.
4. The user can always override per part in the track mapping screen.

## 6. Views and layout

### 6.1 The three views

Landscape, stacked top to bottom.

```
┌──────────────────────────────────────────────────────────┐
│ ♩=80  ⏵  loop A-B   RH LH Both   75% tempo        ★★☆  ⚙ │
├──────────────────────────────────────────────────────────┤
│  Staff view: one endless system scrolling right to left  │
│  𝄞 ──●────●──●───────●───   | playhead fixed at 25%      │
│  𝄢 ────●───────●──●─────                                 │
├──────────────────────────────────────────────────────────┤
│  Falling notes: bars drop toward the keys, length = time │
│      ▌        ▐█          ▌                              │
│      ▌   █    ▐█     █    ▌                              │
├──────────────────────────────────────────────────────────┤
│  Keyboard: exact range of the user's piano, highlighted  │
│ ▕█▕█▕ ▕█▕█▕█▕ ▕█▕█▕ ▕█▕█▕█▕ ▕█▕█▕ ▕█▕█▕█▕                 │
└──────────────────────────────────────────────────────────┘
```

**Staff view**
- One continuous grand staff, horizontal scroll, fixed playhead, unrolled playback order.
- Spacing is strictly proportional to time: a constant number of pixels per beat for the whole piece. At a steady tempo the scroll speed is steady, and the staff lines up with the falling notes.
- Pixels per beat is chosen so the shortest common note value in the piece still fits a note head plus accidental. Dense passages can be zoomed by pinch.
- Clef, key signature and time signature stay pinned at the left edge. Changes are drawn inline and update the pinned header when they pass the playhead.
- Optional note names inside note heads and finger numbers.

**Falling notes**
- Time on the vertical axis, lanes on the horizontal axis, aligned pixel for pixel with the visualizer below. Colour by role.
- Lanes come from the instrument visualizer (10.2). For piano a lane is a key.

**Keyboard**
- Draws exactly the calibrated range. Zooms to the pitch span of the current piece with a margin, pinch and pan.
- Touch plays notes when touch input is enabled and keys are at least 6 mm wide. Below that the keyboard is display only and says so.

If falling notes are on and the keyboard is off, a thin key ruler (black/white pattern plus octave labels) replaces the keyboard so the lanes stay readable.

### 6.2 Layout classes

| Class | Condition | Rule |
|---|---|---|
| `regular` | Height of 480 dp or more | Up to three views stacked |
| `compact` | Height under 480 dp (phones in landscape) | Two full views at most. With staff and falling notes both on, the keyboard is reduced to the key ruler. The toolbar hides while playing and returns on tap. |

Phone defaults: staff + keyboard for lessons, falling notes + keyboard for imported pieces. The whole app is landscape only, for screen space.

Form factors: phone, tablet and Android TV. TV is detected from the UI mode (or the leanback feature); it has no touch input, so the resolver turns touch off, navigation is by D-pad focus, media keys drive the transport, and the theme switches to a ten-foot variant. Nothing in the manifest is required in hardware, so the same build installs on all three.

### 6.3 Switches and the resolver

`SessionConfig` holds what the user asked for. It is never used directly.

| Group | Switch | Values |
|---|---|---|
| Display | `staff`, `fallingNotes`, `visualizer` | each on / off |
| Display | `highlightVirtual` | off / expected / pressed / both |
| Display | `highlightPhysical` | off / expected |
| Display | `noteNames`, `fingering` | off / letters / solfege, on / off |
| Input | `midiIn`, `mic` | each on / off, may be combined |
| Input | `touch` (on-screen keys) | auto (default) / on / off. Auto is on when no instrument is connected (no MIDI device, mic off), off otherwise |
| Input | `autoplay` | off / played roles / all |
| Practice | `judgeOrnaments` | off (default) / on |
| Output | `sound` | speaker synth / MIDI out / none |
| Output | `sounding` | which of: user echo, accompaniment, autoplay, metronome |

`ConfigResolver.resolve(SessionConfig, Capabilities, LayoutClass, Mode) -> ResolvedConfig + List<ConfigIssue>`

Each issue is a `fix` (applied, shown as a hint), a `block` (the switch is disabled in the settings sheet with the reason next to it), a `blockUntilOptIn` (blocked until the user opts in) or a `hint` (nothing changes, the reason is shown).

| Rule | Kind |
|---|---|
| No view enabled: turn the visualizer on | fix |
| `wait` or `tempo` mode with no input and no autoplay: switch to `listen` | fix |
| `fallingNotes` on an instrument whose visualizer has no lanes | block |
| `highlightPhysical` without a key light driver for the connected device | block |
| `highlightPhysical` with a driver whose lights are audible, while `sound` is not MIDI out: needs an explicit "lights will be heard" opt-in | blockUntilOptIn |
| `user echo` with `sound: MIDI out`: off, the piano already sounds what is played on it | fix |
| `user echo` with MIDI in from a device that makes its own sound: off | fix |
| `mic` with speaker sound: allowed, hint to use headphones, see 7.3 | hint |
| `touch` with keys under 6 mm: touch input off | fix |
| `compact` layout with three views: keyboard becomes the ruler | fix |

Resolved configs are saved as named presets, plus one "last used" per piece.

### 6.4 Screens

Home (continue lesson, workout, library) · Course map · Lesson player · Library (pieces, import) · Import and track mapping · Instrument setup (range, devices, latency) · Session settings sheet · Progress.

## 7. Input and output

### 7.1 Capabilities

Each input source and output sink declares what it can do. The matcher, the resolver and the feedback texts read these, so nothing promises more than the hardware delivers.

| Source | Pitch | Octave reliable | Release detected | Velocity | Unpitched onsets |
|---|---|---|---|---|---|
| MIDI in | exact | yes | yes | yes | no |
| Touch keyboard | exact | yes | yes | no | tap pad |
| Mic | estimated | no | no | rough | yes (clap, any strike) |
| Autoplay | exact | yes | yes | yes | yes |

`NoteInput { int? pitch, Timestamp at, bool on, int velocity, SourceId source, InputCertainty certainty }`. A null pitch is an unpitched onset.

### 7.2 MIDI

- `MidiService`: discover USB and BLE devices, open in and out ports independently, and hand out a `MidiConnection` per device with `Stream<NoteInput> notes` and `send(List<int> bytes, {Timestamp? at, Object? tag})`.
- Timestamps are used wherever the platform and plugin provide them, and each port reports this as a capability (`timestampedIn`, `timestampedOut`).
  - In: `flutter_midi_command` delivers a timestamp with every received packet, so judging uses it instead of the time the event reached Dart. Its unit and time base differ per platform and need a conversion to the master clock, checked on both platforms.
  - Out: `flutter_midi_command` 1.4.0 has a timestamped send on Android (`MidiInputPort.send` with a `System.nanoTime` stamp) and on iOS (`MIDIPacket.timeStamp` in host ticks). Messages go to the OS a little early with their stamp. BLE and Linux ignore the stamp, so there, and for echoing devices, messages fire from a short-lookahead timer.
  - Without input timestamps (some BLE devices), arrival time is used and the timing windows for that device are widened.
- Sustain pedal (CC64) is tracked and feeds hold judging (9.2).

Loop guard
- On connect, a probe (an undefined controller on an unused channel) is sent. If it comes back, the device is flagged `echoesInput`.
- For such devices every sent message goes into a queue and an incoming message is dropped only when it equals the head of that queue exactly (status, channel, data). One sent message cancels one returned message.
- App output uses a channel other than the keyboard's transmit channel, so a real key press can never equal a sent message.

Key lights
- The MIDI out port can be open for lights alone while sound goes to the speaker or nowhere.
- `KeyLightDriver { lightOn(pitch, role, at), lightOff(pitch, at), cancelScheduledAfter(t), allOff(); bool audible }`
- Drivers are data: match by device name, then channel, message type, velocity and whether local control must be off. `audible` says whether lighting a key also plays it on that device. Ships with a generic "note on a chosen channel" profile marked audible and a manual profile editor. Each brand must be verified on hardware.
- Timing: in `wait` mode a key lights when its group becomes current. In `tempo` mode it lights one beat ahead, clamped to between 150 ms and 1 s, and goes off when the user plays it or the note ends. A repeated key gets an 80 ms dark gap so the second strike is visible.

### 7.3 Microphone

No neural network in the live path. One detector does everything:

- `SalienceDetector`: a multi-resolution spectrum per audio frame, then for every pitch in the instrument range a harmonic comb score (weighted sum over the fundamental and its harmonics, with stretched tuning for piano). Works when the fundamental is weak, which is the case for low notes on phone mics.
- **Onset**: an energy rise in the strongest third of 24 log bands marks that something was struck, so a note over ringing ones still shows in the bands of its own partials.
- **Two tiers**: a strong onset (9 dB) is judged in full. A weak one (4 dB) only counts when an expected pitch verifies with certainty and its comb at least about doubles; it never yields a wrong note, and it is dropped from 120 ms before to 60 ms after a strong one (key noise ahead of the hammer). This catches soft notes under a held chord, fast repeats and strikes masked by the app's own click.
- **Response** (`MicResponse`, a player setting next to the mic input): every look at a strike is placed so its verdict comes out within a latency budget, the caller's 10 ms input blocks and a frame included. `fast` (default) answers within 100 ms; `medium` within 140 ms; `slow` within 200 ms adds a late look: expected pitches a strike left open are judged again once the 170 ms window lies wholly past it, which bass notes in chords need, and a wrong-note guess waits for it. Analysis windows rise over 90% of their length and fall over the last 10%, so the newest samples weigh most within any budget.
- **Verifying an expected pitch**: its comb score must rise at an onset, and it must beat the comb scores of its sub-harmonic rivals (an octave and a twelfth below). A lower note explains all of the higher note's harmonics plus extra ones in between, so those in-between partials decide. Rival partials count only above the local noise floor of the attack, and partials of other expected notes inside a rival's comb bins are left out.
- **Expected history**: an onset is judged against every pitch expected from 60 ms before it until its verification, so a short note that stopped being expected while the detector waited for its frames still counts. The same pitch is not found twice within 80 ms.
- **Wrong notes**: a strong onset where no expected pitch is verified is a `wrong` verdict. The top comb score is shown as a best guess of what was played, labelled as a guess. No guess when it is an expected pitch, when the app struck a note at the same moment, or in `fast` when an expected chord partly rose but is not verified yet: an unanswered strike, never a false wrong.
- **Limits, stated in the UI**: octave errors are caught when the sub-harmonic test fires and can slip through otherwise, so the "right note, wrong octave" message is only shown for MIDI and touch. Release is not detected, so holds are not judged on mic.
- Monophonic instruments use a plain pitch tracker (YIN/MPM) instead.

Hearing the app's own sound
- The engine keeps the mono mix it rendered, indexed by output frame (`ai_engine_output_read`). `MicStream` reads the frames matching each mic block on the master timeline and passes them to the detector as a reference.
- The salience analyses the reference with the same windows, learns a speaker-to-mic gain per sixth of an octave (minimum of held mic over held reference, frames right after an attack left out) and removes that share from every mic spectrum before the comb. The removed share is the own-sound prediction.
- The onset detector learns the same gain per band and discounts the energy the app added since before its flux baseline, so the app's notes and metronome clicks are not strikes.
- Without a reference (nothing played yet) the per-pitch template prediction from calibration is used.
- When the prediction is too close to call (same pitch, same instant, speaker louder than the piano), the note is marked `notJudged` and left out of the score. In `wait` mode it advances on the onset alone. It is never held against the user and never blocks them.
- Headphones remove the problem and the setup screen says so.

### 7.4 Touch and autoplay

More `NoteInput` sources. Autoplay feeds the expected notes into the same stream with perfect timing, so demo playback, "play the other hand for me" and automated tests use the same path. A tap pad provides unpitched onsets for rhythm steps.

### 7.5 Sound

- `Synth { loadInstrument(SoundSource); scheduleNoteOn(pitch, velocity, atFrame, {channel}); scheduleNoteOff(pitch, atFrame, {channel}); scheduleCc(cc, value, atFrame, {channel}); int get presentedFrame; allNotesOff() }`
- Two hard requirements: events are stamped in audio frames and applied inside the audio callback, and the engine reports the position currently reaching the output. Without both, accompaniment and visuals cannot be aligned.
- Package check (December 2026):

| Package | Scheduled notes | Output clock | Formats | State | Result |
|---|---|---|---|---|---|
| `soundfont_kit` 1.2.0 on `flutter_soloud` | `noteOn(atTime:)` on the engine clock (source checked) | Engine time and playhead, without the device's own output latency | SF2, SF3, SFZ | Active | Rejected after the source check, see below |
| `flutter_sequencer` / `flutter_sequencer2` 0.4.4 | Yes, by beat on a track | Position in beats | SF2, SFZ | No release in 2 to 4 years | Rejected, stale |
| `flutter_midi_pro` 4.0.3 | No, immediate only | No | SF2 | Active | Rejected |

- Decision: the synth is a thin native layer of our own: TinySoundFont for SF2/SF3 on miniaudio, reached over FFI with a lock-free event queue, built with a native assets hook. `soundfont_kit` can start notes at an engine time, but its playhead leaves out the platform output latency (so it is not the position reaching the output that 7.6 needs), and mic capture would run on a second device with its own clock. Our duplex device gives synth, mic and clock one timeline. The app only sees the `Synth` interface.
- `MidiOutSink`: same interface, schedules timestamped MIDI to the piano so its own engine makes the sound.
- `NullSink` for silent sessions.
- One bundled small piano SoundFont, user can import more.

Sound sources versus music: SoundFont and `.npno` are instrument sounds, not scores. They go through `SoundSource` import, not through the score importers. `.npno` is the Nord Piano Library sample format. It has no public specification, so support hinges on a format investigation; the `SoundSource` interface is where it lands if the format turns out to be readable.

### 7.6 Clock and latency

One master clock: the audio output position (`presentedFrame`). The transport, the views and the judging all derive time from it. With `NullSink` or `MidiOutSink` the system monotonic clock is used.

Latencies are stored per device, separately for each direction.

| Value | How it is obtained |
|---|---|
| Speaker / headphone output latency | Reported by the platform (AAudio timestamps, `AVAudioSession.outputLatency`), included in `presentedFrame` |
| Mic input latency | Loopback: the app plays clicks and records them, the round trip minus output latency is the mic latency. Automatic, no user action. |
| Own level at the mic | Same loopback run, used by 7.3 |
| MIDI in | Platform timestamps, treated as zero |
| MIDI out to piano | Small fixed default, adjustable |
| Bluetooth audio | Platform value is often wrong, so a sync screen (a bouncing ball and a click, one slider) lets the user correct it by eye and ear |

Consequences
- Accompaniment, autoplay and metronome are scheduled ahead in frames, so their latency is fully compensated.
- Visuals show the transport position at the presented frame, so what is seen matches what is heard.
- User echo cannot be compensated. Target is under 50 ms from touch to sound, measured on reference devices and shown in instrument setup. Users with a MIDI piano do not need echo since the piano sounds itself.

## 8. Importing music

### 8.1 Symbolic formats

All importers share `ScoreImporter { bool canRead(bytes, name); Score read(bytes, {String? name}) }`.

| Format | Files | Notes |
|---|---|---|
| MIDI | `.mid`, `.midi` | Types 0 and 1. Performance layer read as is. Notation layer built by `Quantizer` (grid snap, tuplet detection, voice separation, rests, ties across bars, key estimation, spelling). |
| MusicXML | `.musicxml`, `.xml`, `.mxl` | Richest source: staves, voices, fingering, spelling, repeats come for free. |
| MuseScore | `.mscz`, `.mscx` | Zip + XML, versions 3 and 4. Parsed directly. |
| ABC | `.abc` | ABC 2.1 including multi-voice (`V:`) tunes and repeats. Also the authoring format for built-in exercises because it is compact and diffable. |

`RepeatUnroller` turns `RepeatStructure` into `PlaybackOrder` for every notation source.

### 8.2 Track mapping

After any import the user sees the parts found in the file and decides, per part: play it, hear it as accompaniment, or mute it, and which role its staves map to. Parts and tracks are already separate in symbolic files, so the split per instrument is exact.

## 9. Practice engine

### 9.1 Modes

| Mode | Transport | Use |
|---|---|---|
| `wait` | Stops at each note group until it is satisfied | New material |
| `tempo` | Runs at scaled tempo with count-in | Drills and songs |
| `listen` | Runs with autoplay, nothing judged | Demo |

Shared controls: role selection (left / right / both for piano), tempo scale, A-B loop, metronome, count-in bars.

#### Tempo while playing

Comparable apps change speed in 5% steps (Yousician, MuseScore), with plus and minus next to a BPM readout (Synthesia), keyboard shortcuts (Soundslice `<` `>`), and loop speed trainers (Soundslice, Melodics Auto BPM, Yousician auto-adjust). We do the same:

- The tempo scale (25% to 150%) can change at any moment, in every mode. The transport re-anchors at the current position, so the music never jumps.
- Output already scheduled (150 ms of sound, up to a beat of key lights) is taken back with `cancelScheduledAfter(now)` and sent again at the new times. The session journals what it handed to the sink until it is due, so held notes and the pedal are undone exactly. MIDI sends already given to the OS (50 ms horizon) still land.
- Controls: minus and plus in 5% steps, a slider, a `♩=72 (75%)` readout and a chip back to the target tempo (100%, or a lesson step's own `tempoScale`). On phones the toolbar hides while playing, but a tempo chip stays and opens a tempo pop-up. Shortcuts: `-` `+` `=` `<` `>` on a keyboard; rewind and fast-forward on a TV remote (D-pad up and down still move focus).
- A piece always opens at its written tempo (100%); no per-piece tempo is stored. The tempo the user set is kept only when replaying the same piece in the same session (Again or restart). Lesson steps start at their own `tempoScale`.
- Stars ignore tempo: perfectly in time at 60% is perfect. The tempo shows on the result card and in the progress list.
- Speed trainer, on an A-B loop: "Speed up as I get it right" runs the loop from a start tempo towards a target. Each finished pass is scored on its own (tempo: correct over expected plus extras; wait: groups right first time; listen: always clean) and `SpeedTrainer.next` decides: clean passes in a row (default 2 at 90%) raise the tempo one step, poor passes in a row (default 2) lower it one step, never below the start. A first pass that starts inside the loop does not count, and moving the tempo by hand restarts the streaks there. The app hears every change as `TempoChanged(scale, reason)`, reason `user` or `trainer`.

### 9.2 Matching and verdicts

Groups
- Expected notes of the played roles whose starts are within 30 ms of each other form one group (a chord).
- With `judgeOrnaments` off, ornament notes are left out of the groups: `wait` mode does not stop for them and playing them is never counted as `extra`. With it on they are matched like any other note, and lesson data can force it on for a step that teaches an ornament.
- Notes of roles that are not being played are ignored when the user plays them anyway. Playing both hands while only one is graded costs nothing.

`wait` mode
- A group is satisfied when every pitch in it has had a fresh onset since the group became current, and all of them are down at the same moment. On mic, "at the same moment" becomes "onsets within 300 ms".
- A key still held from the previous group does not count, unless the note is tied.
- A repeated note needs a new onset: note-off then note-on over MIDI, a new energy rise over mic.
- A wrong key does not advance. It flashes red and marks the group "not first try".

`tempo` mode
- Each incoming note is paired with the nearest unmatched expected note of the same pitch inside the timing window. A note cannot be paired with a group that is already past.
- Notes that pair with nothing are `extra`.
- Over MIDI, a note shorter than 50 ms at very low velocity is treated as a brushed key and ignored.

Verdict per note, three independent parts:

| Part | Values | Notes |
|---|---|---|
| `pitch` | `ok`, `wrongOctave`, `wrong`, `notJudged` | `wrongOctave` only from sources with reliable octaves |
| `onset` | `perfect`, `early`, `late`, `missed` | Windows scale with tempo and are wider on mic |
| `hold` | `ok`, `short`, `notJudged` | Held for at least 70% of the written length, sustain pedal counts as holding. Notes shorter than half a beat and sources without release detection are `notJudged`. |

Scoring
- `wait`: share of groups satisfied on the first try.
- `tempo`: `correct / (expected + extra)`, where correct needs `pitch ok` and an onset that is not `missed`. `hold: short` and early/late lower the star count, not the accuracy.
- `SessionResult { accuracy, timing histogram, per-note verdicts, stars, extras, recording }`. Star thresholds are per step, set in the lesson data.
- Feedback events drive all views: note head and bar colour, key flash, optional light on the real key.

### 9.3 Step kinds

Every lesson step is a mode plus overrides. No step has an engine of its own.

| Kind | Mode | Display override | Matching |
|---|---|---|---|
| `intro` | `listen` | As configured, with text card | None |
| `discover` | `wait` | As configured | Normal |
| `drill`, `song` | `tempo` | As configured | Normal |
| `rhythm` | `tempo` | Staff shows a single-line rhythm, tap pad shown | `anyPitch`: any onset from any source counts (key, tap, clap). Only `onset` is judged. |
| `ear` | `listen` then `wait` | Phase 1 plays the phrase. Phase 2 hides staff, falling notes and expected highlights, keeps pressed highlights. | Normal, on the hidden notes. Replay button. Notes are revealed after three failed tries on a group, and the step then scores as not first try. |

### 9.4 Curriculum

- `Course > Lane / Stage > Lesson > Step`.
- `app/assets/curriculum/courses.yaml` lists the courses in order; each course is a file in `courses/` (`basics`, `scales`, `rhythm`, `chords`, `songs`).
- Lessons are data files in `app/assets/curriculum/lessons/`: metadata plus ABC snippets and a default `SessionConfig`. Adding a lesson needs no code.
- Each step is tagged with skills (`note:C4`, `role:lh`, `rhythm:eighths`, `interval:third`, `chord:C`). Results update a per-skill mastery score with decay over time.
- `ExerciseGenerator { Score generate(Map<String, double> weakSkills, GeneratorRole role, int bars, int seed) }` builds drills from weak skills. The 5 minute workout is three generated drills plus one known song.
- First course (`basics`): stage 1 runs Notes (keyboard geography, middle C), Right hand and Left hand (C position) side by side, then a check-up; stage 2 adds reading across both staves, G position and Both hands (alternating, then together); stage 3 opens Rhythm (eighth notes) and Chords (C, G, F). The lane and stage lists live in `app/assets/curriculum/courses/basics.yaml`.

The course is a set of lanes, one per thing being trained (Notes, Right hand, Left hand, Both hands, Rhythm, Chords), drawn as a left to right path because the app runs in landscape. Each course file lists the lanes, then stages: each stage gives every lane its lessons in order and may end with a check-up, an ordinary lesson file that spans all lanes and mixes the skills of every lane up to that column. A lesson is done when every step has at least one star. Inside a lane a lesson opens when the one before it is done or tested out, so lanes advance in parallel and the first lesson of each lane at the start of the path is open from day one. A lane whose material depends on others (hands together, rhythm, chords) starts after a check-up and opens when that check-up is passed or every lesson before it is done. Check-ups are always open; one is passed when every step has `checkupPassStars` (2) stars or more, and passing it tests out every lesson and check-up before it in every lane. Lane progress alone is enough to move past a check-up; the check-up is the shortcut. Progress is derived from step stars in `sessions`, so nothing new is stored. Home's Continue goes to the leftmost open lesson on the path.

## 10. Instrument setup

### 10.1 Range calibration

- **MIDI**: "press the lowest key", then "press the highest key". Read directly.
- **Mic**: first "how many keys?" with the standard sizes (25, 37, 49, 61, 73, 76, 88), which gives the range without listening. Then "play your lowest key" as a check, held for a second, detected with the harmonic comb. The detected note is shown with semitone and octave nudge buttons, because the lowest piano notes are the hardest to hear on a phone mic.
- **No instrument**: pick a size.

Stored as `InstrumentProfile.range` per device, so a tablet used with two keyboards remembers both.

Notes outside the range are never removed or rewritten. The stored `Score` always keeps the original pitches, and the range only affects how a session presents them:
- `appPlays` (default): the note stays on the staff and in the falling lane (pinned to the edge of the keyboard with an arrow), the app sounds it at the right time, and the user is not judged on it.
- `transpose`: the session shifts the whole piece by octaves when that makes everything fit.
- `fold`: the session moves only the offending notes by an octave.

`transpose` and `fold` are session-time transforms on a copy. Replay, autoplay and export always use the original notes. Session recordings keep the original expected note next to what was presented and what was played, so mastery tracking and the exercise generator learn from the real piece and not from the adapted one.

### 10.2 Beyond piano

`InstrumentProfile { id, name, PitchRange range, int transposition, bool polyphonic, List<Clef> clefs, List<Role> roles, VisualizerKind visualizer, double stretchCentsPerOctave, bool stiffStrings }`

What is generic today
- Score model, importers, engine, staff view, MIDI and mic paths. They read the profile and roles, enforced by the lint rule in section 4.
- Monophonic instruments without MIDI use the mic with the plain pitch tracker, which is far more reliable than polyphonic detection.
- Transposing instruments set `transposition`. The staff shows written pitch, the engine judges sounding pitch.

What each instrument must bring
- A `VisualizerKind` the app maps to a view (`keyboard`, `pitchMeter`), and `InstrumentProfile.lanes()` returning its `LaneLayout?`.
- `LaneLayout { LaneSlot? slotOf(NoteEvent) }` maps a note, not a pitch, to a lane. Piano maps pitch to key. A fretted instrument would map to a string, using a string/fret position stored on the note by a `PositionAssigner` at import. An instrument with no natural lanes returns no layout, and the resolver blocks the falling view for it.
- Its roles, or a single default role.

Honest scope: falling notes are a keyboard idea. They carry over to instruments with a row of lanes and not to the rest, which rely on the staff and the visualizer.

A second profile (a monophonic mic instrument with one role and no lanes) is built right after mic input, to catch piano assumptions early.

### 10.3 Tuner

For people tuning their own instrument, not technicians: a big note name, a needle that glides as the pin turns, a green zone, and "Too low, tune up" / "Too high, tune down". It opens from a home tile and from instrument setup.

- **Finding the note.** The plain pitch tracker (YIN) runs every 1024 samples. While a note holds, its frame shrinks to four periods of that note, which still notices a move to the octave below; an energy jump or a lost note brings back the full frame.
- **The needle.** Every 40 ms the partials of the last 0.12 to 0.4 s are fitted with the string's stiffness held at what was measured (`PartialAnalyzer` with `fixedB`). That follows a turning pin about a quarter second behind, lightly smoothed, and the meter animates between readings so 25 updates a second read as one movement.
- **Stiffness per note.** Partial n of a stiff string sits at `n f0 sqrt(1 + B n^2)`, so `(f_n / n)^2` is a straight line in `n^2` and one weighted least squares gives `f0` and `B`, with outliers dropped (a partial the hammer missed, noise). Every 250 ms this runs over everything held since the attack (the first 80 ms left out), up to 0.5 to 1.5 s depending on the register; when the live pitch moves more than 6 cents from it, the window starts again. It also catches a tracker an octave off, and finds bass notes whose fundamental the mic barely hears from their upper partials. On synthetic strings it reads within 0.02 cents and 0.5% of B.
- **Where to aim.** `InharmonicityModel` starts from the upright curve the mic detector uses and bends towards each measured note (a Gaussian kernel posterior mean in log10 B). One measurement per strike is kept, merged by precision. `TuningCurve` then solves one least squares problem for all 88 notes: octaves (2:1 to 8:4), twelfths and double octaves each ask two partials to coincide, weighted by how audible those partials are, so the bass leans on 6:3 octaves and the treble on 2:1, with A4 at 440 Hz. A typical upright comes out about 12 cents flat at A0 and 24 cents sharp at C8. Instruments without stiff strings (`InstrumentProfile.stiffStrings` false) stay in equal temperament. The learned notes are stored per instrument (settings row `inharmonicity:<profileId>`) and "Start over for another piano" clears them.
- **Speed.** Peaks come from one zero padded FFT of a Hann window (native, double precision), placed between bins through the window's spectral shape, then polished on the exact DTFT for all partials in one native pass. Low notes are decimated first (linear phase, nothing shifts), since precision depends on duration, not sample rate. The exact all-DTFT path stays as `PartialAnalyzer(exact: true)`, and a test holds the fast path to within 0.01 cents and 0.3% of it. Against the first version: fits 60 to 150 times faster, the whole tuner from several seconds of CPU per second of audio to well under a tenth.

## 11. State and persistence

- State: Riverpod. One `SessionController` owns transport + engine + resolved config for the lesson player; views subscribe to narrow slices so a 60 fps scroll does not rebuild the tree.
- Rendering: staff, falling notes and visualizer are `CustomPainter`s driven by a single `Ticker` reading the master clock (7.6), not by widget rebuilds. Music glyphs come from the Bravura SMuFL font.
- Persistence: drift (SQLite). Tables: `pieces`, `piece_parts`, `session_configs`, `instrument_profiles`, `device_latencies`, `sessions`, `session_notes`, `skill_mastery`, `sound_sources`. Imported files are kept as-is on disk next to a cached serialized `Score` with a schema version; a version change re-imports from the original file.

## 12. Testing

- `score_io`: golden files per format. The same tune in MusicXML, MuseScore and ABC must give equal notation and performance layers. Its MIDI export must give an equal performance layer.
- `RepeatUnroller`: fixtures for repeats, voltas, D.C. al fine, D.S. al coda.
- `Quantizer` and `HandSplitter`: fixtures with known answers.
- `practice_engine`: scripted `NoteInput` sequences against a fixed score, asserting each verdict part. Cases: repeated notes, tied notes, ornaments with `judgeOrnaments` on and off, chord rolled versus together, extra notes, other-hand notes, short holds, pedal holds. Autoplay must always score 100%.
- `ConfigResolver`: one test per rule in 6.3, plus a property test that every resolved config has a view and a way to progress.
- Loop guard: a returned copy is dropped, a real key press of the same pitch is kept.
- Mic detection on real piano: MAPS Disklavier sets `ENSTDkAm` (room mics) and `ENSTDkCl` (close mics), CC BY-NC-SA, kept outside the repo. `audio_io/test/mic_dataset_test.dart` (tag `dataset`) scores recall, precision, onset versus verification misses, wrong notes shown to the player, and false accepts of near-miss wrong notes, per category (isolated, repeated, trills, staccato, random and usual chords by polyphony, pieces). `MAPS_APP=1` mixes the app's accompaniment and metronome in through a simulated phone speaker. `MIC_TUNE` overrides detector thresholds for sweeps. Setup, metrics and results: `docs/mic_dataset.md`.
- Mic scenarios on the bundled piano (`mic_scenarios_test.dart`, always run): chords, fast repeats, melody over a held chord, legato, and the app's own accompaniment with and without the reference.
- Views: golden images for the seven non-empty combinations of the three views, in both layout classes.

## 13. Build order

Each stage is usable on its own.

1. Score model with both layers, MIDI + MusicXML import, repeat unrolling, synth with frame scheduling (package check first), master clock, falling notes + keyboard, autoplay.
2. Timestamped MIDI in, range calibration, matcher with all three verdict parts, wait and tempo modes, role selection, config resolver.
3. Staff view, quantizer, MuseScore + ABC import, presets, compact layout.
4. Curriculum, step kinds including rhythm and ear, exercise generator, progress, workouts.
5. Microphone input, loopback calibration, own-sound subtraction.
6. Second instrument profile (monophonic, mic).
7. MIDI out as sound sink, loop guard, key light drivers.
8. Sound source import.

## 14. Risks

| Risk | Mitigation |
|---|---|
| `soundfont_kit` may not expose per-note scheduling or the output clock | Confirm in its source before building on it, own native layer as the fallback behind the same interface |
| MIDI out has no timestamped send in the plugin | Short-lookahead timer, own send plugin if jitter is audible |
| Mic accuracy on chords and octaves | Harmonic comb with sub-harmonic test, limits declared as capabilities instead of hidden |
| App sound drowns the piano at the mic | Level prediction, `notJudged` instead of false verdicts, headphone hint |
| Bluetooth audio latency | Manual sync screen |
| MIDI to readable notation | Quantizer with fixtures; falling notes always show the true performance |
| Key light protocols differ per brand, some are audible | Data driven profiles, `audible` flag enforced by the resolver |
| Touch echo latency on Android | Measured and shown, not needed with a MIDI piano |
| `.npno` is undocumented | Isolated behind `SoundSource`; SoundFont covers the need meanwhile |
