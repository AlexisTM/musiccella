import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:midi_io/midi_io.dart';
import 'package:score_model/score_model.dart';

import '../data/db.dart';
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
    final driver = KeyLightDriver(c, _draft.build());
    final clock = ref.read(clockHubProvider);
    final now = clock.now();
    for (var i = 0; i < 8; i++) {
      final at = now + Duration(milliseconds: 150 * i);
      driver.lightOn(60 + [0, 2, 4, 5, 7, 9, 11, 12][i], 'rh', at);
      driver.lightOff(60 + [0, 2, 4, 5, 7, 9, 11, 12][i], at + const Duration(milliseconds: 140));
    }
  }

  Future<void> _save() async {
    final profile = _draft.build();
    final db = ref.read(databaseProvider);
    final rows = await db.select(db.keyLightProfileRows).get();
    for (final r in rows) {
      final p = KeyLightProfile.fromJson(jsonDecode(r.json) as Map<String, Object?>);
      if (p.id == profile.id) await (db.delete(db.keyLightProfileRows)..where((t) => t.id.equals(r.id))).go();
    }
    await db
        .into(db.keyLightProfileRows)
        .insert(KeyLightProfileRowsCompanion.insert(json: jsonEncode(profile.toJson())));
    await ref.read(midiProvider.notifier).reloadLights();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final keyboardChannel = ref.watch(midiProvider).connection?.transmitChannel;
    final issues = _draft.validate(keyboardChannel: keyboardChannel);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Key light profile'),
        actions: [TextButton(onPressed: _draft.isValid ? _save : null, child: const Text('Save'))],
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
            label: Text('Test: light ${pitchName(60)} to ${pitchName(72)}'),
          ),
        ],
      ),
    );
  }
}
