import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:practice_engine/practice_engine.dart' show NoteNames;

import '../views/keyboard.dart' show noteLabel;
import 'providers.dart';

/// How notes are named everywhere a name shows: C D E or Do Re Mi.
class NoteSystemController extends AsyncNotifier<NoteNames> {
  static const _key = 'noteSystem';

  @override
  Future<NoteNames> build() async =>
      await ref.watch(databaseProvider).setting(_key) == NoteNames.solfege.name ? NoteNames.solfege : NoteNames.letters;

  Future<void> set(NoteNames system) async {
    state = AsyncData(system);
    await ref.read(databaseProvider).putSetting(_key, system.name);
  }
}

final noteSystemProvider = AsyncNotifierProvider<NoteSystemController, NoteNames>(NoteSystemController.new);

/// The current system, letters until the setting has loaded.
extension NoteSystemRead on WidgetRef {
  NoteNames watchNoteSystem() => watch(noteSystemProvider).value ?? NoteNames.letters;

  /// A pitch with its octave, like C4 or Do4; for use in build.
  String pitchText(int pitch) => noteLabel(pitch, watchNoteSystem(), octave: true);

  /// Same as [pitchText], outside build.
  String readPitchText(int pitch) =>
      noteLabel(pitch, read(noteSystemProvider).value ?? NoteNames.letters, octave: true);
}
