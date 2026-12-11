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

  @override
  State<StaffView> createState() => _StaffViewState();
}

class _StaffViewState extends State<StaffView> {
  late StaffLayout _base;
  StaffLayout? _scaled;
  late double _zoom;
  double _pinchStart = 1;

  @override
  void initState() {
    super.initState();
    _zoom = widget.zoom.clamp(widget.minZoom, widget.maxZoom);
    _compute();
  }

  @override
  void didUpdateWidget(StaffView old) {
    super.didUpdateWidget(old);
    if (!identical(old.score, widget.score) ||
        old.part != widget.part ||
        old.noteNames != widget.noteNames ||
        old.fingering != widget.fingering) {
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
                position: widget.position,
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
