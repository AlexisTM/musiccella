import 'dart:math';

import 'package:practice_engine/practice_engine.dart';
import 'package:score_model/score_model.dart';
import 'package:test/test.dart';

const _midi = Capabilities(
  midiIn: InputCapabilities.midi,
  micAvailable: true,
  touchAvailable: true,
  keyWidthMm: 10,
  midiOutAvailable: true,
  keyLightDriver: true,
);

({ResolvedConfig config, List<ConfigIssue> issues}) _resolve(
  SessionConfig c, {
  Capabilities caps = _midi,
  LayoutClass layout = LayoutClass.regular,
  Mode mode = Mode.tempo,
}) => ConfigResolver.resolve(c, caps, layout, mode);

ConfigIssue? _issue(List<ConfigIssue> issues, ConfigRule rule) {
  for (final i in issues) {
    if (i.rule == rule) return i;
  }
  return null;
}

void main() {
  group('ConfigResolver rules', () {
    test('no view enabled turns the visualizer on (fix)', () {
      final r = _resolve(SessionConfig.defaults.copyWith(staff: false, fallingNotes: false, visualizer: false));
      expect(r.config.visualizer, isTrue);
      final i = _issue(r.issues, ConfigRule.noView)!;
      expect(i.kind, IssueKind.fix);
      expect(i.target, ConfigSwitch.visualizer);
    });

    test('wait or tempo with no input and no autoplay switches to listen (fix)', () {
      final c = SessionConfig.defaults.copyWith(midiIn: false, mic: false, touch: TouchMode.off);
      for (final mode in [Mode.wait, Mode.tempo]) {
        final r = _resolve(c, mode: mode);
        expect(r.config.mode, Mode.listen);
        expect(_issue(r.issues, ConfigRule.noInput)!.kind, IssueKind.fix);
        expect(_issue(r.issues, ConfigRule.noInput)!.target, ConfigSwitch.mode);
      }
      final withAutoplay = _resolve(c.copyWith(autoplay: AutoplayMode.playedRoles));
      expect(withAutoplay.config.mode, Mode.tempo);
      expect(_issue(withAutoplay.issues, ConfigRule.noInput), isNull);
    });

    test('falling notes without lanes are blocked', () {
      final r = _resolve(SessionConfig.defaults, caps: _midi.copyWith(visualizerHasLanes: false));
      expect(r.config.fallingNotes, isFalse);
      expect(_issue(r.issues, ConfigRule.fallingNoLanes)!.kind, IssueKind.block);
      expect(_issue(r.issues, ConfigRule.fallingNoLanes)!.target, ConfigSwitch.fallingNotes);
    });

    test('physical highlight without a key light driver is blocked', () {
      final r = _resolve(
        SessionConfig.defaults.copyWith(highlightPhysical: HighlightPhysical.expected),
        caps: _midi.copyWith(keyLightDriver: false),
      );
      expect(r.config.highlightPhysical, HighlightPhysical.off);
      expect(_issue(r.issues, ConfigRule.lightsNoDriver)!.kind, IssueKind.block);
    });

    test('audible lights without MIDI out are blocked until opted in', () {
      final c = SessionConfig.defaults.copyWith(highlightPhysical: HighlightPhysical.expected);
      final caps = _midi.copyWith(keyLightsAudible: true);
      final blocked = _resolve(c, caps: caps);
      expect(blocked.config.highlightPhysical, HighlightPhysical.off);
      expect(_issue(blocked.issues, ConfigRule.lightsAudible)!.kind, IssueKind.blockUntilOptIn);

      final opted = _resolve(c.copyWith(lightsAudibleOptIn: true), caps: caps);
      expect(opted.config.highlightPhysical, HighlightPhysical.expected);
      expect(_issue(opted.issues, ConfigRule.lightsAudible), isNull);

      final viaMidiOut = _resolve(c.copyWith(sound: SoundOutput.midiOut), caps: caps);
      expect(viaMidiOut.config.highlightPhysical, HighlightPhysical.expected);
    });

    test('user echo with MIDI out sound is turned off (fix)', () {
      final r = _resolve(SessionConfig.defaults.copyWith(sound: SoundOutput.midiOut, midiIn: false));
      expect(r.config.sounding, isNot(contains(Sounding.userEcho)));
      expect(r.config.sounding, contains(Sounding.accompaniment));
      expect(_issue(r.issues, ConfigRule.echoWithMidiOut)!.kind, IssueKind.fix);
      expect(_issue(r.issues, ConfigRule.echoWithMidiOut)!.target, ConfigSwitch.sounding);
    });

    test('user echo with a MIDI instrument that makes its own sound is turned off (fix)', () {
      final r = _resolve(SessionConfig.defaults);
      expect(r.config.sounding, isNot(contains(Sounding.userEcho)));
      expect(_issue(r.issues, ConfigRule.echoWithOwnSound)!.kind, IssueKind.fix);

      final silentController = _midi.copyWith(midiIn: InputCapabilities.midi.copyWith(makesOwnSound: false));
      final kept = _resolve(SessionConfig.defaults, caps: silentController);
      expect(kept.config.sounding, contains(Sounding.userEcho));
    });

    test('mic with speaker sound is allowed with a headphone hint', () {
      final r = _resolve(SessionConfig.defaults.copyWith(mic: true));
      expect(r.config.mic, isTrue);
      expect(_issue(r.issues, ConfigRule.micWithSpeaker)!.kind, IssueKind.hint);
      expect(_issue(r.issues, ConfigRule.micWithSpeaker)!.target, ConfigSwitch.mic);
    });

    test('touch with keys under 6 mm is turned off and the visualizer is display only', () {
      final r = _resolve(SessionConfig.defaults.copyWith(touch: TouchMode.on), caps: _midi.copyWith(keyWidthMm: 5.5));
      expect(r.config.touch, isFalse);
      expect(r.config.touchDisplayOnly, isTrue);
      expect(_issue(r.issues, ConfigRule.touchSmallKeys)!.kind, IssueKind.fix);
      expect(_resolve(SessionConfig.defaults).config.touchDisplayOnly, isFalse);
    });

    test('compact layout with three views turns the visualizer into the ruler (fix)', () {
      final r = _resolve(SessionConfig.defaults, layout: LayoutClass.compact);
      expect(r.config.visualizer, isFalse);
      expect(r.config.keyRuler, isTrue);
      expect(r.config.staff && r.config.fallingNotes, isTrue);
      expect(_issue(r.issues, ConfigRule.compactThreeViews)!.kind, IssueKind.fix);
      expect(_resolve(SessionConfig.defaults).config.keyRuler, isFalse);
    });

    test('falling notes with the visualizer off get the key ruler', () {
      final r = _resolve(SessionConfig.defaults.copyWith(visualizer: false));
      expect(r.config.keyRuler, isTrue);
      expect(_issue(r.issues, ConfigRule.compactThreeViews), isNull);
      expect(
        _resolve(SessionConfig.defaults.copyWith(visualizer: false, fallingNotes: false)).config.keyRuler,
        isFalse,
      );
    });

    test('touch is unavailable on a device without touch', () {
      final r = _resolve(SessionConfig.defaults, caps: _midi.copyWith(touchAvailable: false));
      expect(r.config.touch, isFalse);
      expect(r.config.touchDisplayOnly, isFalse);
      expect(_issue(r.issues, ConfigRule.touchUnavailable)!.kind, IssueKind.block);
    });

    test('mic is off when no microphone is available', () {
      final r = _resolve(SessionConfig.defaults.copyWith(mic: true), caps: _midi.copyWith(micAvailable: false));
      expect(r.config.mic, isFalse);
      expect(_issue(r.issues, ConfigRule.micUnavailable)!.kind, IssueKind.block);
    });

    test('MIDI in is off when no device is connected', () {
      final r = _resolve(SessionConfig.defaults, caps: _midi.copyWith(clearMidiIn: true));
      expect(r.config.midiIn, isFalse);
      expect(_issue(r.issues, ConfigRule.midiInUnavailable)!.kind, IssueKind.block);
    });

    test('MIDI out sound without a port is blocked and falls back to the speaker', () {
      final r = _resolve(
        SessionConfig.defaults.copyWith(sound: SoundOutput.midiOut),
        caps: _midi.copyWith(midiOutAvailable: false),
      );
      expect(r.config.sound, SoundOutput.speakerSynth);
      expect(_issue(r.issues, ConfigRule.midiOutUnavailable)!.kind, IssueKind.block);
    });

    test('touch needs the full visualizer on screen', () {
      final r = _resolve(SessionConfig.defaults.copyWith(midiIn: false, touch: TouchMode.on, visualizer: false));
      expect(r.config.touch, isFalse);
      expect(_issue(r.issues, ConfigRule.touchNeedsVisualizer)!.kind, IssueKind.fix);
      expect(r.config.mode, Mode.listen);
    });
  });

  group('touch mode', () {
    const noInstrument = Capabilities(touchAvailable: true, keyWidthMm: 10, micAvailable: true);

    test('compact with three views hides falling notes when touch is on', () {
      for (final (c, caps) in [
        (SessionConfig.defaults, noInstrument),
        (SessionConfig.defaults.copyWith(touch: TouchMode.on), _midi),
      ]) {
        final r = _resolve(c, caps: caps, layout: LayoutClass.compact);
        expect((r.config.staff, r.config.visualizer, r.config.fallingNotes), (true, true, false));
        expect(r.config.keyRuler, isFalse);
        expect(r.config.touch, isTrue);
        expect(r.config.mode, Mode.tempo);
        final i = _issue(r.issues, ConfigRule.compactKeepsTouch)!;
        expect((i.kind, i.target), (IssueKind.fix, ConfigSwitch.fallingNotes));
        expect(_issue(r.issues, ConfigRule.compactThreeViews), isNull);
      }
    });

    test('compact with three views keeps the ruler when touch cannot be used', () {
      for (final caps in [noInstrument.copyWith(keyWidthMm: 5), noInstrument.copyWith(touchAvailable: false)]) {
        final r = _resolve(SessionConfig.defaults, caps: caps, layout: LayoutClass.compact);
        expect((r.config.visualizer, r.config.fallingNotes, r.config.keyRuler), (false, true, true));
        expect(r.config.touch, isFalse);
        expect(_issue(r.issues, ConfigRule.compactThreeViews), isNotNull);
        expect(_issue(r.issues, ConfigRule.compactKeepsTouch), isNull);
      }
      final off = _resolve(
        SessionConfig.defaults.copyWith(touch: TouchMode.off),
        caps: noInstrument,
        layout: LayoutClass.compact,
      );
      expect(off.config.keyRuler, isTrue);
    });

    test('auto turns touch on when there is no instrument input', () {
      final r = _resolve(SessionConfig.defaults, caps: noInstrument);
      expect(SessionConfig.defaults.touch, TouchMode.auto);
      expect(r.config.touch, isTrue);
      expect(r.config.mode, Mode.tempo);
    });

    test('auto turns touch off with a MIDI device, without an issue', () {
      final r = _resolve(SessionConfig.defaults);
      expect(r.config.touch, isFalse);
      expect(r.issues.where((i) => i.target == ConfigSwitch.touch), isEmpty);
    });

    test('auto turns touch off when the mic is on', () {
      final r = _resolve(SessionConfig.defaults.copyWith(mic: true), caps: noInstrument);
      expect(r.config.mic, isTrue);
      expect(r.config.touch, isFalse);
    });

    test('auto sees the mic as off when it is unavailable', () {
      final r = _resolve(SessionConfig.defaults.copyWith(mic: true), caps: noInstrument.copyWith(micAvailable: false));
      expect(r.config.touch, isTrue);
    });

    test('explicit on keeps touch with a MIDI device', () {
      expect(_resolve(SessionConfig.defaults.copyWith(touch: TouchMode.on)).config.touch, isTrue);
    });

    test('explicit off keeps touch off and the listen fix sees it', () {
      final r = _resolve(SessionConfig.defaults.copyWith(touch: TouchMode.off), caps: noInstrument);
      expect(r.config.touch, isFalse);
      expect(r.config.mode, Mode.listen);
    });

    test('touch mode JSON, including legacy booleans', () {
      expect(SessionConfig.fromJson({'touch': true}).touch, TouchMode.on);
      expect(SessionConfig.fromJson({'touch': false}).touch, TouchMode.off);
      expect(SessionConfig.fromJson({}).touch, TouchMode.auto);
      for (final m in TouchMode.values) {
        final c = SessionConfig.defaults.copyWith(touch: m);
        expect(c.toJson()['touch'], m.name);
        expect(SessionConfig.fromJson(c.toJson()), c);
      }
    });
  });

  test('every resolved config has a view and a way to progress', () {
    final rng = Random(7);
    const inputs = [null, InputCapabilities.midi];
    bool b() => rng.nextBool();
    for (var i = 0; i < 20000; i++) {
      final c = SessionConfig(
        staff: b(),
        fallingNotes: b(),
        visualizer: b(),
        highlightVirtual: HighlightVirtual.values[rng.nextInt(4)],
        highlightPhysical: HighlightPhysical.values[rng.nextInt(2)],
        midiIn: b(),
        mic: b(),
        touch: TouchMode.values[rng.nextInt(3)],
        autoplay: AutoplayMode.values[rng.nextInt(3)],
        sound: SoundOutput.values[rng.nextInt(3)],
        sounding: {
          for (final s in Sounding.values)
            if (b()) s,
        },
        lightsAudibleOptIn: b(),
      );
      final caps = Capabilities(
        midiIn: inputs[rng.nextInt(2)]?.copyWith(makesOwnSound: b()),
        micAvailable: b(),
        touchAvailable: b(),
        keyWidthMm: 3 + rng.nextDouble() * 10,
        visualizerHasLanes: b(),
        keyLightDriver: b(),
        keyLightsAudible: b(),
        midiOutAvailable: b(),
      );
      final layout = LayoutClass.values[rng.nextInt(2)];
      final mode = Mode.values[rng.nextInt(3)];
      final r = ConfigResolver.resolve(c, caps, layout, mode).config;
      final reason = 'config $i';

      expect(r.anyView, isTrue, reason: reason);
      expect(r.mode == Mode.listen || r.anyInput || r.autoplay != AutoplayMode.off, isTrue, reason: reason);
      if (r.midiIn) expect(caps.midiIn, isNotNull, reason: reason);
      if (r.mic) expect(caps.micAvailable, isTrue, reason: reason);
      if (r.touch) {
        expect(caps.touchAvailable && caps.keyWidthMm >= 6 && r.visualizer, isTrue, reason: reason);
      }
      if (r.fallingNotes) expect(caps.visualizerHasLanes, isTrue, reason: reason);
      if (r.fallingNotes && !r.visualizer) expect(r.keyRuler, isTrue, reason: reason);
      if (layout == LayoutClass.compact) {
        expect([r.staff, r.fallingNotes, r.visualizer].where((v) => v).length, lessThan(3), reason: reason);
      }
      if (r.highlightPhysical == HighlightPhysical.expected) {
        expect(caps.keyLightDriver, isTrue, reason: reason);
        expect(
          !caps.keyLightsAudible || r.sound == SoundOutput.midiOut || r.lightsAudibleOptIn,
          isTrue,
          reason: reason,
        );
      }
      if (r.sound == SoundOutput.midiOut) {
        expect(r.sounding, isNot(contains(Sounding.userEcho)), reason: reason);
        expect(caps.midiOutAvailable, isTrue, reason: reason);
      }
      final wantsTouch =
          c.touch == TouchMode.on ||
          (c.touch == TouchMode.auto && caps.midiIn == null && !(c.mic && caps.micAvailable));
      if (wantsTouch && caps.touchAvailable && caps.keyWidthMm >= 6 && c.visualizer) {
        expect(r.touch, isTrue, reason: reason);
      }
      final again = ConfigResolver.resolve(r.toSessionConfig(), caps, layout, mode).config;
      expect(again.toSessionConfig(), r.toSessionConfig(), reason: reason);
      expect(again.keyRuler, r.keyRuler, reason: reason);
    }
  });

  test('SessionConfig JSON round trip and tolerant decoding', () {
    final c = SessionConfig.defaults.copyWith(
      staff: false,
      highlightVirtual: HighlightVirtual.pressed,
      noteNames: NoteNames.solfege,
      autoplay: AutoplayMode.all,
      sounding: {Sounding.metronome},
      outOfRange: OutOfRangePolicy.fold,
    );
    expect(SessionConfig.fromJson(c.toJson()), c);
    expect(SessionConfig.fromJson({'staff': false, 'sound': 'bogus'}), SessionConfig.defaults.copyWith(staff: false));
  });
}
