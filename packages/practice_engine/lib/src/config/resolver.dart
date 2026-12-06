import 'config.dart';

/// Turns the user's switches into a config that works on this device (6.3).
///
/// Blocks are reported whenever a switch cannot be used, whatever its
/// requested value, so the settings sheet can disable it. Fixes and hints are
/// reported only when they change or concern the requested config.
abstract final class ConfigResolver {
  static const minTouchKeyWidthMm = 6.0;

  static ({ResolvedConfig config, List<ConfigIssue> issues}) resolve(
    SessionConfig c,
    Capabilities caps,
    LayoutClass layout,
    Mode mode,
  ) {
    final issues = <ConfigIssue>[];
    void add(ConfigRule rule, ConfigSwitch target, IssueKind kind, String reason) =>
        issues.add(ConfigIssue(target: target, kind: kind, reason: reason, rule: rule));

    final staff = c.staff;
    var falling = c.fallingNotes;
    var visualizer = c.visualizer;
    var lights = c.highlightPhysical;
    var midiIn = c.midiIn;
    var mic = c.mic;
    var sound = c.sound;
    final sounding = {...c.sounding};
    var effectiveMode = mode;
    var keyRuler = false;
    var touchDisplayOnly = false;

    if (caps.midiIn == null) {
      add(ConfigRule.midiInUnavailable, ConfigSwitch.midiIn, IssueKind.block, 'No MIDI input device is connected.');
      midiIn = false;
    }
    if (!caps.micAvailable) {
      add(ConfigRule.micUnavailable, ConfigSwitch.mic, IssueKind.block, 'The microphone is not available.');
      mic = false;
    }
    var touch = switch (c.touch) {
      TouchMode.on => true,
      TouchMode.off => false,
      TouchMode.auto => caps.midiIn == null && !mic,
    };
    if (!caps.touchAvailable) {
      add(ConfigRule.touchUnavailable, ConfigSwitch.touch, IssueKind.block, 'This device has no touch screen.');
      touch = false;
    } else if (caps.keyWidthMm < minTouchKeyWidthMm) {
      touchDisplayOnly = true;
      if (touch) {
        add(
          ConfigRule.touchSmallKeys,
          ConfigSwitch.touch,
          IssueKind.fix,
          'Keys are narrower than 6 mm, so the visualizer is display only.',
        );
        touch = false;
      }
    }

    if (!caps.midiOutAvailable) {
      add(ConfigRule.midiOutUnavailable, ConfigSwitch.sound, IssueKind.block, 'No MIDI output device is connected.');
      if (sound == SoundOutput.midiOut) sound = SoundOutput.speakerSynth;
    }

    if (!caps.visualizerHasLanes) {
      add(
        ConfigRule.fallingNoLanes,
        ConfigSwitch.fallingNotes,
        IssueKind.block,
        'This instrument has no lanes for falling notes.',
      );
      falling = false;
    }

    if (!caps.keyLightDriver) {
      add(
        ConfigRule.lightsNoDriver,
        ConfigSwitch.highlightPhysical,
        IssueKind.block,
        'The connected device has no key light driver.',
      );
      lights = HighlightPhysical.off;
    } else if (caps.keyLightsAudible && sound != SoundOutput.midiOut && !c.lightsAudibleOptIn) {
      add(
        ConfigRule.lightsAudible,
        ConfigSwitch.highlightPhysical,
        IssueKind.blockUntilOptIn,
        'Lighting a key also sounds it on this device. Confirm that lights will be heard.',
      );
      lights = HighlightPhysical.off;
    }

    if (sounding.contains(Sounding.userEcho)) {
      if (sound == SoundOutput.midiOut) {
        add(
          ConfigRule.echoWithMidiOut,
          ConfigSwitch.sounding,
          IssueKind.fix,
          'The instrument already sounds what is played on it.',
        );
        sounding.remove(Sounding.userEcho);
      } else if (midiIn && caps.midiIn!.makesOwnSound) {
        add(
          ConfigRule.echoWithOwnSound,
          ConfigSwitch.sounding,
          IssueKind.fix,
          'The MIDI instrument makes its own sound.',
        );
        sounding.remove(Sounding.userEcho);
      }
    }

    if (mic && sound == SoundOutput.speakerSynth) {
      add(
        ConfigRule.micWithSpeaker,
        ConfigSwitch.mic,
        IssueKind.hint,
        'Use headphones so the microphone hears only the instrument.',
      );
    }

    if (!staff && !falling && !visualizer) {
      add(ConfigRule.noView, ConfigSwitch.visualizer, IssueKind.fix, 'At least one view is needed.');
      visualizer = true;
    }
    if (layout == LayoutClass.compact && staff && falling && visualizer) {
      if (touch) {
        add(
          ConfigRule.compactKeepsTouch,
          ConfigSwitch.fallingNotes,
          IssueKind.fix,
          'Small screens show two views at most; falling notes are hidden so the on-screen keys stay playable.',
        );
        falling = false;
      } else {
        add(
          ConfigRule.compactThreeViews,
          ConfigSwitch.visualizer,
          IssueKind.fix,
          'Small screens show two views at most; the visualizer becomes a key ruler.',
        );
        visualizer = false;
      }
    }
    if (falling && !visualizer) keyRuler = true;

    if (touch && !visualizer) {
      add(
        ConfigRule.touchNeedsVisualizer,
        ConfigSwitch.touch,
        IssueKind.fix,
        'Touch input needs the full visualizer on screen.',
      );
      touch = false;
    }

    if (mode != Mode.listen && !midiIn && !mic && !touch && c.autoplay == AutoplayMode.off) {
      add(ConfigRule.noInput, ConfigSwitch.mode, IssueKind.fix, 'No input and no autoplay: the session only listens.');
      effectiveMode = Mode.listen;
    }

    return (
      config: ResolvedConfig(
        staff: staff,
        fallingNotes: falling,
        visualizer: visualizer,
        highlightVirtual: c.highlightVirtual,
        highlightPhysical: lights,
        noteNames: c.noteNames,
        fingering: c.fingering,
        midiIn: midiIn,
        mic: mic,
        touch: touch,
        autoplay: c.autoplay,
        judgeOrnaments: c.judgeOrnaments,
        sound: sound,
        sounding: Set.unmodifiable(sounding),
        lightsAudibleOptIn: c.lightsAudibleOptIn,
        outOfRange: c.outOfRange,
        mode: effectiveMode,
        keyRuler: keyRuler,
        touchDisplayOnly: touchDisplayOnly,
      ),
      issues: List.unmodifiable(issues),
    );
  }
}
