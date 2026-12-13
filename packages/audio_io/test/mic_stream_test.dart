import 'package:audio_io/audio_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:score_model/score_model.dart';

Future<void> sleep(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

void main() {
  // The loopback stands in for the player's instrument, so nothing is taken out as the app's own sound.
  Future<(AudioEngine, MicStream)> loopbackMic() async {
    final e = await AudioEngine.start(testBackend: const AudioTestBackend(loopbackDelay: Duration(milliseconds: 15)));
    addTearDown(e.dispose);
    await e.synth.loadSoundFontFile('../../app/assets/sounds/piano.sf3');
    final mic = await e.openMic()
      ..subtractOwnSound = false;
    return (e, mic);
  }

  test('the mic is read while the main isolate is busy', () async {
    final (_, mic) = await loopbackMic();
    var polls = 0;
    mic.onPoll = (_, samples) {
      if (samples > 0) polls++;
    };
    await sleep(200);
    polls = 0;
    final busy = Stopwatch()..start();
    while (busy.elapsedMilliseconds < 600) {}
    await sleep(30);
    expect(polls, greaterThan(20));
  }, timeout: const Timeout(Duration(seconds: 30)));

  Future<void> sameNotes(MultiPitchModel? model) async {
    final (e, mic) = await loopbackMic();
    final detection = model == null ? MicDetection.standard : MicDetection.ai;
    mic.setDetection(detection, model: model);
    const range = PitchRange(21, 108);
    const expected = {60, 67};
    final blocks = <MicBlock>[];
    final notes = <NoteInput>[];
    final heard = mic.blocks.listen(blocks.add);
    final found = mic.notes.listen(notes.add);
    mic
      ..setExpected(expected)
      ..setInstrument(range, polyphonic: true);
    await sleep(400);
    final at = e.clock.now() + const Duration(milliseconds: 100);
    e.synth
      ..scheduleNoteOn(60, 100, at)
      ..scheduleNoteOn(67, 90, at)
      ..scheduleNoteOff(60, at + const Duration(milliseconds: 300))
      ..scheduleNoteOff(67, at + const Duration(milliseconds: 300))
      ..scheduleNoteOn(67, 90, at + const Duration(milliseconds: 600))
      ..scheduleNoteOff(67, at + const Duration(milliseconds: 900))
      ..own.cancelAfter(-1);
    await sleep(2200);
    await heard.cancel();
    await found.cancel();

    List<String> detect(int skip) {
      final d = NoteDetector(
        sampleRate: e.sampleRate,
        range: range,
        tuning: NoteDetectorTuning.forResponse(mic.response, detection: detection),
        analysis: mic.response.analysis,
        mpeModel: model,
      )..setExpected(expected);
      final base = blocks[skip].firstIndex;
      final out = <String>[];
      for (final b in blocks.skip(skip)) {
        for (final n in d.process(b.samples)) {
          final frame = n.sample + base + (b.firstTimelineFrame - b.firstIndex);
          out.add('${n.pitch} ${e.clock.frameToTimestamp(frame).micros} ${n.on} ${n.velocity} ${n.certainty.name}');
        }
      }
      d.dispose();
      return out;
    }

    final got = [for (final n in notes) '${n.pitch} ${n.at.micros} ${n.on} ${n.velocity} ${n.certainty.name}'];
    expect(notes.where((n) => n.on).map((n) => n.pitch), containsAll(expected));
    // A poll may slip in between starting the blocks and the new detector.
    expect([detect(0), detect(1)], anyElement(equals(got)));
  }

  test('notes are those a detector on this isolate finds in the same blocks', () async {
    await sameNotes(null);
  }, timeout: const Timeout(Duration(seconds: 30)));

  test(
    'and with the network judging chords',
    () async {
      await sameNotes(MultiPitchModel.fromDirectory('assets/mpe'));
    },
    skip: !MultiPitchEstimator.available,
    timeout: const Timeout(Duration(seconds: 30)),
  );

  test('reopening right after an unawaited close gives a working mic', () async {
    final (e, mic) = await loopbackMic();
    final closing = mic.close();
    final again = await e.openMic();
    await closing;
    expect(again, isNot(same(mic)));
    expect(again.isClosed, isFalse);
    final blocks = <MicBlock>[];
    final sub = again.blocks.listen(blocks.add);
    await sleep(200);
    await sub.cancel();
    expect(blocks, isNotEmpty);
  }, timeout: const Timeout(Duration(seconds: 30)));
}
