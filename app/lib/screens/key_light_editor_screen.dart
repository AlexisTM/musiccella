import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:midi_io/midi_io.dart';

import '../data/db.dart';
import '../state/note_system.dart';
import '../state/providers.dart';
import '../state/services.dart';

/// Manual key light profile for keyboards not in the built-in list. Each
/// brand needs checking on real hardware, so there is a test button.
class KeyLightEditorScreen extends ConsumerStatefulWidget {
  const KeyLightEditorScreen({super.key, required this.deviceName, this.existing});
  final String deviceName;
  final KeyLightProfile? existing;

  @override
  ConsumerState<KeyLightEditorScreen> createState() => _KeyLightEditorScreenState();
}

class _KeyLightEditorScreenState extends ConsumerState<KeyLightEditorScreen> {
  late KeyLightProfileDraft _draft = widget.existing != null && widget.existing!.id.startsWith('custom-')
      ? KeyLightProfileDraft.fromProfile(widget.existing!)
      : KeyLightProfileDraft.forDevice(widget.deviceName);
  bool _saving = false;
  KeyLightDriver? _testDriver;
  Timer? _testEnd;
  late final ProviderContainer _container;

  static const _issueText = {
    KeyLightDraftIssue.labelEmpty: 'Give the profile a name.',
    KeyLightDraftIssue.deviceNameBlank: 'Device names cannot be blank.',
    KeyLightDraftIssue.channelOutOfRange: 'Channel must be 1 to 16.',
    KeyLightDraftIssue.velocityOutOfRange: 'Velocity must be 1 to 127.',
    KeyLightDraftIssue.sameChannelAsKeyboard:
        'This is the channel your keyboard sends on; lights may echo as key presses.',
  };

  Future<void> _test() async {
    final c = ref.read(midiProvider).connection;
    if (c == null || !_draft.isValid) return;
    _endTest();
    final driver = _testDriver = KeyLightDriver(c, _draft.build());
    final clock = ref.read(clockHubProvider);
    final now = clock.now();
    for (var i = 0; i < 8; i++) {
      final at = now + Duration(milliseconds: 150 * i);
      driver.lightOn(60 + [0, 2, 4, 5, 7, 9, 11, 12][i], 'rh', at);
      driver.lightOff(60 + [0, 2, 4, 5, 7, 9, 11, 12][i], at + const Duration(milliseconds: 140));
    }
    _testEnd = Timer(const Duration(milliseconds: 1500), _endTest);
  }

  /// Disposing the test driver turns local control back on, so the live driver gets it off again.
  void _endTest() {
    _testEnd?.cancel();
    _testEnd = null;
    final driver = _testDriver;
    _testDriver = null;
    if (driver == null) return;
    driver.dispose();
    final live = _container.read(midiProvider).lights;
    if (live != null && live.connection == driver.connection && live.profile.requiresLocalControlOff) {
      driver.connection.setLocalControl(false);
    }
  }

  @override
  void initState() {
    super.initState();
    _container = ProviderScope.containerOf(context, listen: false);
  }

  @override
  void dispose() {
    _endTest();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final draft = _draft;
    final db = ref.read(databaseProvider);
    final midi = ref.read(midiProvider.notifier);
    try {
      await db.transaction(() async {
        final rows = await db.select(db.keyLightProfileRows).get();
        final stored = [
          for (final r in rows) (r.id, KeyLightProfile.fromJson(jsonDecode(r.json) as Map<String, Object?>).id),
        ];
        final profile = draft.build(taken: {for (final s in stored) s.$2}..remove(draft.id));
        for (final (rowId, id) in stored) {
          if (id == profile.id) await (db.delete(db.keyLightProfileRows)..where((t) => t.id.equals(rowId))).go();
        }
        await db
            .into(db.keyLightProfileRows)
            .insert(KeyLightProfileRowsCompanion.insert(json: jsonEncode(profile.toJson())));
      });
      await midi.reloadLights();
      if (mounted) Navigator.of(context).pop();
    } on Object catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not save: $e')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final keyboardChannel = ref.watch(midiProvider).connection?.transmitChannel;
    final issues = _draft.validate(keyboardChannel: keyboardChannel);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Key light profile'),
        actions: [TextButton(onPressed: _draft.isValid && !_saving ? _save : null, child: const Text('Save'))],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextFormField(
            initialValue: _draft.label,
            decoration: const InputDecoration(labelText: 'Name'),
            onChanged: (v) => setState(() => _draft = _draft.copyWith(label: v)),
          ),
          const SizedBox(height: 12),
          TextFormField(
            initialValue: _draft.deviceNames.join(', '),
            decoration: const InputDecoration(labelText: 'Device names (comma separated)'),
            onChanged: (v) =>
                setState(() => _draft = _draft.copyWith(deviceNames: [for (final s in v.split(',')) s.trim()])),
          ),
          ListTile(
            title: const Text('Channel'),
            trailing: DropdownButton<int>(
              value: _draft.channel,
              items: [for (var ch = 0; ch < 16; ch++) DropdownMenuItem(value: ch, child: Text('${ch + 1}'))],
              onChanged: (v) => setState(() => _draft = _draft.copyWith(channel: v)),
            ),
          ),
          ListTile(
            title: const Text('Message'),
            trailing: DropdownButton<KeyLightMessage>(
              value: _draft.message,
              items: const [
                DropdownMenuItem(value: KeyLightMessage.noteOn, child: Text('Note on')),
                DropdownMenuItem(value: KeyLightMessage.polyPressure, child: Text('Key pressure')),
              ],
              onChanged: (v) => setState(() => _draft = _draft.copyWith(message: v)),
            ),
          ),
          ListTile(
            title: Text('Velocity ${_draft.velocity}'),
            subtitle: Slider(
              min: 1,
              max: 127,
              value: _draft.velocity.toDouble(),
              onChanged: (v) => setState(() => _draft = _draft.copyWith(velocity: v.round())),
            ),
          ),
          SwitchListTile(
            title: const Text('Needs local control off'),
            value: _draft.requiresLocalControlOff,
            onChanged: (v) => setState(() => _draft = _draft.copyWith(requiresLocalControlOff: v)),
          ),
          SwitchListTile(
            title: const Text('Lighting a key also plays it'),
            subtitle: const Text('Then lights are only used when you allow them to be heard.'),
            value: _draft.audible,
            onChanged: (v) => setState(() => _draft = _draft.copyWith(audible: v)),
          ),
          for (final i in issues)
            ListTile(leading: Icon(i.blocking ? Icons.error : Icons.warning_amber), title: Text(_issueText[i]!)),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _draft.isValid ? _test : null,
            icon: const Icon(Icons.lightbulb),
            label: Text('Test: light ${ref.pitchText(60)} to ${ref.pitchText(72)}'),
          ),
        ],
      ),
    );
  }
}
