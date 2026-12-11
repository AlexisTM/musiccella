import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:score_model/score_model.dart';

import 'layout_types.dart';
import 'staff_layout.dart';
import 'staff_painter.dart';

/// Scrolling practice staff for one part. The engraving is computed once per
/// score, part and options; pinch zoom only changes pixels per quarter.
class StaffView extends StatefulWidget {
  const StaffView({
    super.key,
    required this.score,
    required this.part,
    required this.position,
    this.noteNames = NoteNames.off,
    this.fingering = false,
    this.playheadFraction = 0.25,
    this.noteColours = const {},
    this.roleColour,
    this.hideNotes = false,
    this.appPlays = const {},
    this.palette,
    this.staffSpace,
    this.zoom = 1,
    this.minZoom = 0.3,
    this.maxZoom = 4,
    this.onZoomChanged,
    this.tab,
  });

  final Score score;
  final PartId part;

  /// Fractional performance tick under the playhead.
  final ValueListenable<double> position;
  final NoteNames noteNames;
  final bool fingering;
  final double playheadFraction;
  final Map<NoteEventId, Color> noteColours;
  final Color Function(RoleId)? roleColour;
  final bool hideNotes;
  final Set<NoteEventId> appPlays;

  /// Defaults to [StaffPalette.fromTheme].
  final StaffPalette? palette;

  /// Logical pixels between staff lines; by default fitted to the height.
  final double? staffSpace;

  /// Initial factor over the automatic pixels per quarter.
  final double zoom;
  final double minZoom;
  final double maxZoom;
  final ValueChanged<double>? onZoomChanged;

  /// Tablature under the staves, from each note's string and fret; null for none.
  final TabStaff? tab;

  @override
  State<StaffView> createState() => _StaffViewState();
}

class _StaffViewState extends State<StaffView> {
  late StaffLayout _base;
  StaffLayout? _scaled;
  late double _zoom;
  double _pinchStart = 1;
  late _EasedPosition _scroll;

  @override
  void initState() {
    super.initState();
    _zoom = widget.zoom.clamp(widget.minZoom, widget.maxZoom);
    _scroll = _EasedPosition(widget.position);
    _compute();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(StaffView old) {
    super.didUpdateWidget(old);
    if (old.position != widget.position) {
      _scroll.dispose();
      _scroll = _EasedPosition(widget.position);
    }
    if (!identical(old.score, widget.score) ||
        old.part != widget.part ||
        old.noteNames != widget.noteNames ||
        old.fingering != widget.fingering ||
        old.tab != widget.tab) {
      _compute();
    }
    if (old.zoom != widget.zoom) {
      _zoom = widget.zoom.clamp(widget.minZoom, widget.maxZoom);
    } else if (old.minZoom != widget.minZoom || old.maxZoom != widget.maxZoom) {
      _zoom = _zoom.clamp(widget.minZoom, widget.maxZoom);
    }
  }

  void _compute() {
    _base = StaffLayout.compute(
      widget.score,
      part: widget.part,
      noteNames: widget.noteNames,
      fingering: widget.fingering,
      tab: widget.tab,
    );
    _scaled = null;
  }

  StaffLayout _layoutFor(double staffSpace) {
    final ppq = _base.autoSpacesPerQuarter * staffSpace * _zoom;
    final cached = _scaled;
    if (cached != null && cached.staffSpace == staffSpace && cached.pixelsPerQuarter == ppq) {
      return cached;
    }
    return _scaled = _base.copyWith(staffSpace: staffSpace, pixelsPerQuarter: ppq);
  }

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette ?? StaffPalette.fromTheme(Theme.of(context));
    return LayoutBuilder(
      builder: (context, constraints) {
        final fitted = constraints.maxHeight.isFinite
            ? (constraints.maxHeight / _base.heightInSpaces).clamp(4.0, 20.0)
            : StaffLayout.defaultStaffSpace;
        final layout = _layoutFor(widget.staffSpace ?? fitted);
        _scroll.layout = layout;
        final height = constraints.maxHeight.isFinite ? constraints.maxHeight : layout.height;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onScaleStart: (_) => _pinchStart = _zoom,
          onScaleUpdate: (d) {
            if (d.pointerCount < 2) return;
            final z = (_pinchStart * d.horizontalScale).clamp(widget.minZoom, widget.maxZoom);
            if (z == _zoom) return;
            setState(() => _zoom = z);
            widget.onZoomChanged?.call(z);
          },
          child: RepaintBoundary(
            child: CustomPaint(
              size: Size(constraints.maxWidth, height),
              painter: StaffPainter(
                layout: layout,
                position: _scroll,
                playheadFraction: widget.playheadFraction,
                noteColours: widget.noteColours,
                roleColour: widget.roleColour,
                hideNotes: widget.hideNotes,
                appPlays: widget.appPlays,
                palette: palette,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The tick the painter scrolls to. Room before a change can be squeezed into
/// a few ticks; this spreads it over at least a quarter and eases in and out,
/// so the staff never lurches. It meets the real tick again at the change.
class _EasedPosition extends ChangeNotifier implements ValueListenable<double> {
  _EasedPosition(this._source) {
    _source.addListener(notifyListeners);
  }

  final ValueListenable<double> _source;
  StaffLayout? _layout;
  Float64List _ticks = Float64List(0);
  Float64List _extras = Float64List(0);

  set layout(StaffLayout l) {
    if (identical(l, _layout)) return;
    _layout = l;
    final bp = l.engraving.breakpoints;
    final n = bp.length;
    final ticks = Float64List(n), extras = Float64List(n);
    for (var i = 0; i < n; i++) {
      ticks[i] = bp[i].$1;
      extras[i] = bp[i].$2;
    }
    final w = l.ticksPerQuarter.toDouble();
    for (var k = 1; k < n; k++) {
      final flatStart = k == 1 || extras[k - 1] == extras[k - 2];
      if (extras[k] <= extras[k - 1] || !flatStart) continue;
      final floor = k == 1 ? double.negativeInfinity : ticks[k - 2];
      ticks[k - 1] = math.max(floor, math.min(ticks[k - 1], ticks[k] - w));
    }
    _ticks = ticks;
    _extras = extras;
  }

  @override
  double get value {
    final t = _source.value;
    final l = _layout;
    final n = _ticks.length;
    if (l == null || n == 0 || l.pixelsPerTick <= 0) return t;
    double extra;
    if (t <= _ticks[0]) {
      extra = _extras[0];
    } else if (t >= _ticks[n - 1]) {
      extra = _extras[n - 1];
    } else {
      var lo = 0, hi = n - 1;
      while (hi - lo > 1) {
        final mid = (lo + hi) >> 1;
        if (_ticks[mid] <= t) {
          lo = mid;
        } else {
          hi = mid;
        }
      }
      final f = (t - _ticks[lo]) / (_ticks[hi] - _ticks[lo]);
      extra = _extras[lo] + (_extras[hi] - _extras[lo]) * f * f * (3 - 2 * f);
    }
    return l.tickOfX(t * l.pixelsPerTick + extra * l.staffSpace);
  }

  @override
  void dispose() {
    _source.removeListener(notifyListeners);
    super.dispose();
  }
}
