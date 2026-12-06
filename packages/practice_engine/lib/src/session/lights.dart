import 'package:score_model/score_model.dart';

/// Lights on the real instrument's keys. Times are master clock timestamps;
/// a time in the past means now.
abstract interface class LightSink {
  void lightOn(int pitch, RoleId role, Timestamp at);
  void lightOff(int pitch, Timestamp at);

  /// Drops light changes scheduled after [t]; lit keys stay lit.
  void cancelScheduledAfter(Timestamp t);
  void allOff();
}
