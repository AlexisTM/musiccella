import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:practice_engine/practice_engine.dart';

import '../session/session_controller.dart';
import '../state/guitar.dart';
import '../state/providers.dart';
import '../state/services.dart';
import '../views/mic_button.dart';
import 'instrument_setup_screen.dart' show MicResponseTile;
import 'metronome_controls.dart';

/// Every switch of 6.3. Blocked switches are disabled with their reason;
/// fixes the resolver applied are shown as hints.
class SessionSettingsSheet extends ConsumerStatefulWidget {
  const SessionSettingsSheet({super.key, required this.controller});
  final SessionController controller;

  @override
  ConsumerState<SessionSettingsSheet> createState() => _SessionSettingsSheetState();
}

class _SessionSettingsSheetState extends ConsumerState<SessionSettingsSheet> {
  SessionController get c => widget.controller;
  SessionConfig get r => c.requested;
  Future<void> _resolving = Future.value();

  // One resolve at a time, so a slow older one cannot land after a newer one.
  Future<void> _set(SessionConfig next) async {
    c.requested = next;
    final run = _resolving = _resolving.catchError((_) {}).then((_) => c.resolve());
    await run;
    if (mounted) setState(() {});
  }

  List<ConfigIssue> _issues(ConfigSwitch s) => c.issues.where((i) => i.target == s).toList();

  String? _blockReason(ConfigSwitch s) {
    for (final i in _issues(s)) {
      if (i.kind == IssueKind.block) return i.reason;
      if (i.kind == IssueKind.blockUntilOptIn && !r.lightsAudibleOptIn) return i.reason;
    }
    return null;
  }

  String? _hint(ConfigSwitch s) {
    final hints = _issues(s)
        .where((i) => i.kind != IssueKind.block && i.kind != IssueKind.blockUntilOptIn)
        .map((i) => i.reason);
    return hints.isEmpty ? null : hints.join(' ');
  }

  Widget _switch(String title, ConfigSwitch s, bool value, ValueChanged<bool> onChanged) {
    final blocked = _blockReason(s);
    final hint = _hint(s);
    return SwitchListTile(
      title: Text(title),
      subtitle: blocked != null || hint != null ? Text(blocked ?? hint!) : null,
      value: value && blocked == null,
      onChanged: blocked == null ? onChanged : null,
    );
  }

  Widget _choice<T extends Enum>(
    String title,
    ConfigSwitch s,
    T value,
    List<(T, String)> options,
    ValueChanged<T> onChanged,
  ) {
    final blocked = _blockReason(s);
    final hint = _hint(s);
    return ListTile(
      title: Text(title),
      subtitle: blocked != null || hint != null ? Text(blocked ?? hint!) : null,
      trailing: DropdownButton<T>(
        value: value,
        onChanged: blocked == null ? (v) => onChanged(v as T) : null,
        items: [for (final (v, label) in options) DropdownMenuItem(value: v, child: Text(label))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final presets = ref.watch(presetsProvider).value ?? const [];
    Widget header(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Text(t, style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.primary)),
    );
    final soundingLabels = {
      Sounding.userEcho: 'What I play',
      Sounding.accompaniment: 'Accompaniment',
      Sounding.autoplay: 'Autoplay',
    };
    final lightsNeedOptIn = c.issues.any((i) => i.kind == IssueKind.blockUntilOptIn);
    final guitar = c.profile.fretted;
    final recorder = c.profile.id == 'recorder';
    final keys = !guitar && !recorder;
    final threeD = ref.watch(guitarProvider).value?.highway3d ?? true;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      builder: (context, scroll) => ListView(
        controller: scroll,
        children: [
          ListTile(
            title: Text('Session settings', style: theme.textTheme.titleLarge),
            trailing: IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.of(context).pop()),
          ),
          header('Display'),
          _switch(guitar ? 'Staff and tab' : 'Staff', ConfigSwitch.staff, r.staff, (v) => _set(r.copyWith(staff: v))),
          if (!recorder)
            _switch(
              guitar ? 'Highway' : 'Falling notes',
              ConfigSwitch.fallingNotes,
              r.fallingNotes,
              (v) => _set(r.copyWith(fallingNotes: v)),
            ),
          if (guitar)
            SwitchListTile(
              key: const Key('highway3d'),
              title: const Text('3D'),
              subtitle: const Text('The highway leans away like a neck seen from above'),
              value: threeD,
              onChanged: r.fallingNotes ? (v) => ref.read(guitarProvider.notifier).setHighway3d(v) : null,
            ),
          _switch(
            guitar
                ? 'Neck'
                : recorder
                ? 'Fingering'
                : 'Keys',
            ConfigSwitch.visualizer,
            r.visualizer,
            (v) => _set(r.copyWith(visualizer: v)),
          ),
          if (!recorder)
            _choice('Highlight on screen', ConfigSwitch.highlightVirtual, r.highlightVirtual, const [
              (HighlightVirtual.off, 'Off'),
              (HighlightVirtual.expected, 'Next notes'),
              (HighlightVirtual.pressed, 'What I press'),
              (HighlightVirtual.both, 'Both'),
            ], (v) => _set(r.copyWith(highlightVirtual: v))),
          if (keys)
            _choice('Light keys on my piano', ConfigSwitch.highlightPhysical, r.highlightPhysical, const [
              (HighlightPhysical.off, 'Off'),
              (HighlightPhysical.expected, 'Next notes'),
            ], (v) => _set(r.copyWith(highlightPhysical: v))),
          if (keys && (lightsNeedOptIn || r.lightsAudibleOptIn))
            CheckboxListTile(
              title: const Text('Lights will be heard'),
              subtitle: const Text('On this piano lighting a key also plays it. Allow it anyway.'),
              value: r.lightsAudibleOptIn,
              onChanged: (v) => _set(r.copyWith(lightsAudibleOptIn: v ?? false)),
            ),
          _choice('Note names', ConfigSwitch.noteNames, r.noteNames, const [
            (NoteNames.off, 'Off'),
            (NoteNames.letters, 'C D E'),
            (NoteNames.solfege, 'Do Re Mi'),
          ], (v) => _set(r.copyWith(noteNames: v))),
          if (keys)
            _switch('Finger numbers', ConfigSwitch.fingering, r.fingering, (v) => _set(r.copyWith(fingering: v))),
          header('Input'),
          _switch(
            keys ? 'MIDI keyboard' : 'MIDI instrument',
            ConfigSwitch.midiIn,
            r.midiIn,
            (v) => _set(r.copyWith(midiIn: v)),
          ),
          // One switch for the whole app; the player rebuilds the session when the sheet closes.
          _switch('Microphone', ConfigSwitch.mic, ref.watch(micOnProvider), (v) => toggleMic(context, ref, v)),
          if (ref.watch(micOnProvider) && !recorder) const MicResponseTile(),
          if (!recorder)
            _choice(guitar ? 'On-screen neck' : 'On-screen keys', ConfigSwitch.touch, r.touch, [
              (TouchMode.auto, guitar ? 'Auto: on without a guitar' : 'Auto: on without a piano'),
              (TouchMode.on, 'On'),
              (TouchMode.off, 'Off'),
            ], (v) => _set(r.copyWith(touch: v))),
          _choice('Autoplay', ConfigSwitch.autoplay, r.autoplay, const [
            (AutoplayMode.off, 'Off'),
            (AutoplayMode.playedRoles, 'My part'),
            (AutoplayMode.all, 'Everything'),
          ], (v) => _set(r.copyWith(autoplay: v))),
          header('Practice'),
          _switch(
            'Judge ornaments',
            ConfigSwitch.judgeOrnaments,
            r.judgeOrnaments,
            (v) => _set(r.copyWith(judgeOrnaments: v)),
          ),
          // Guitar and recorder pieces are arranged to fit already.
          if (keys)
            ListTile(
              title: const Text('Notes outside my keyboard'),
              subtitle: const Text('The piece itself is never changed.'),
              trailing: DropdownButton<OutOfRangePolicy>(
                value: r.outOfRange,
                onChanged: (v) => _set(r.copyWith(outOfRange: v)),
                items: const [
                  DropdownMenuItem(value: OutOfRangePolicy.appPlays, child: Text('The app plays them')),
                  DropdownMenuItem(value: OutOfRangePolicy.transpose, child: Text('Move the piece by octaves')),
                  DropdownMenuItem(value: OutOfRangePolicy.fold, child: Text('Move just those notes')),
                ],
              ),
            ),
          header('Sound'),
          _choice('Sound comes from', ConfigSwitch.sound, r.sound, [
            (SoundOutput.speakerSynth, 'This device'),
            (SoundOutput.midiOut, keys ? 'My piano (MIDI out)' : 'My instrument (MIDI out)'),
            (SoundOutput.none, 'Nowhere'),
          ], (v) => _set(r.copyWith(sound: v))),
          for (final s in Sounding.values.where((s) => s != Sounding.metronome))
            CheckboxListTile(
              title: Text(soundingLabels[s]!),
              subtitle: _hint(ConfigSwitch.sounding) != null && s == Sounding.userEcho
                  ? Text(_hint(ConfigSwitch.sounding)!)
                  : null,
              value: r.sounding.contains(s) && (s != Sounding.userEcho || c.config.sounding.contains(s)),
              onChanged: (v) =>
                  _set(r.copyWith(sounding: v == true ? {...r.sounding, s} : ({...r.sounding}..remove(s)))),
            ),
          const MetronomeControls(),
          header('Presets'),
          for (final (name, cfg) in presets)
            ListTile(
              title: Text(name),
              onTap: () => _set(cfg),
              trailing: IconButton(
                icon: const Icon(Icons.delete_outline),
                onPressed: () => ref.read(presetRepoProvider).deletePreset(name),
              ),
            ),
          ListTile(
            leading: const Icon(Icons.save),
            title: const Text('Save as preset'),
            onTap: () async {
              final name = await _askName(context);
              if (name != null && name.isNotEmpty) await ref.read(presetRepoProvider).savePreset(name, r);
            },
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Future<String?> _askName(BuildContext context) {
    final ctl = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Preset name'),
        content: TextField(controller: ctl, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, ctl.text.trim()), child: const Text('Save')),
        ],
      ),
    );
  }
}
