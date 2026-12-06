// Generated from Bravura.json and SMuFL glyphnames.json (Bravura 1.482).
// Units are staff spaces, y up, as in the SMuFL metadata.

class Glyph {
  const Glyph(this.codepoint, this.left, this.bottom, this.right, this.top, this.advance, {this.stemUp, this.stemDown});

  final int codepoint;
  final double left;
  final double bottom;
  final double right;
  final double top;
  final double advance;
  final (double, double)? stemUp;
  final (double, double)? stemDown;

  double get width => right - left;
  String get char => String.fromCharCode(codepoint);
}

abstract final class Smufl {
  static const staffLineThickness = 0.13;
  static const stemThickness = 0.12;
  static const beamThickness = 0.5;
  static const beamSpacing = 0.25;
  static const legerLineThickness = 0.16;
  static const legerLineExtension = 0.4;
  static const thinBarlineThickness = 0.16;
  static const thickBarlineThickness = 0.5;
  static const thinThickBarlineSeparation = 0.4;
  static const tieEndpointThickness = 0.1;
  static const tieMidpointThickness = 0.22;
  static const tupletBracketThickness = 0.16;

  static const gClef = Glyph(0xE050, 0.0, -2.632, 2.684, 4.392, 2.684);
  static const gClef8vb = Glyph(0xE052, 0.0, -3.512, 2.684, 4.392, 2.656);
  static const gClef8va = Glyph(0xE053, 0.0, -2.632, 2.684, 5.28, 2.684);
  static const gClef15mb = Glyph(0xE051, 0.0, -3.524, 2.684, 4.392, 2.684);
  static const gClef15ma = Glyph(0xE054, 0.0, -2.632, 2.684, 5.276, 2.684);
  static const fClef = Glyph(0xE062, -0.02, -2.54, 2.736, 1.048, 2.736);
  static const fClef8vb = Glyph(0xE064, -0.02, -2.976, 2.736, 1.048, 2.736);
  static const fClef8va = Glyph(0xE065, -0.02, -2.54, 2.736, 1.98, 2.736);
  static const fClef15mb = Glyph(0xE063, -0.02, -2.968, 2.736, 1.048, 2.736);
  static const fClef15ma = Glyph(0xE066, -0.02, -2.54, 2.736, 1.984, 2.736);
  static const cClef = Glyph(0xE05C, 0.0, -2.024, 2.796, 2.024, 2.796);
  static const cClef8vb = Glyph(0xE05D, 0.0, -2.964, 2.796, 2.024, 2.796);
  static const unpitchedPercussionClef1 = Glyph(0xE069, 0.0, -1.0, 1.528, 1.0, 1.528);
  static const timeSig0 = Glyph(0xE080, 0.08, -1.0, 1.8, 1.004, 1.88);
  static const timeSig1 = Glyph(0xE081, 0.08, -1.0, 1.256, 1.004, 1.336);
  static const timeSig2 = Glyph(0xE082, 0.08, -1.028, 1.704, 1.016, 1.784);
  static const timeSig3 = Glyph(0xE083, 0.08, -1.004, 1.604, 0.996, 1.684);
  static const timeSig4 = Glyph(0xE084, 0.08, -1.0, 1.8, 1.004, 1.88);
  static const timeSig5 = Glyph(0xE085, 0.08, -1.004, 1.532, 0.984, 1.612);
  static const timeSig6 = Glyph(0xE086, 0.08, -0.996, 1.656, 1.004, 1.736);
  static const timeSig7 = Glyph(0xE087, 0.08, -1.0, 1.684, 0.996, 1.764);
  static const timeSig8 = Glyph(0xE088, 0.08, -1.036, 1.664, 1.036, 1.744);
  static const timeSig9 = Glyph(0xE089, 0.08, -0.996, 1.656, 1.004, 1.736);
  static const noteheadDoubleWhole = Glyph(
    0xE0A0,
    0.0,
    -0.62,
    2.396,
    0.62,
    2.396,
    stemUp: (2.036, 0.004),
    stemDown: (0.36, 0.004),
  );
  static const noteheadWhole = Glyph(0xE0A2, 0.0, -0.5, 1.688, 0.5, 1.688);
  static const noteheadHalf = Glyph(0xE0A3, 0.0, -0.5, 1.18, 0.5, 1.18, stemUp: (1.18, 0.168), stemDown: (0.0, -0.168));
  static const noteheadBlack = Glyph(
    0xE0A4,
    0.0,
    -0.5,
    1.18,
    0.5,
    1.18,
    stemUp: (1.18, 0.168),
    stemDown: (0.0, -0.168),
  );
  static const restDoubleWhole = Glyph(0xE4E2, 0.0, 0.0, 0.5, 1.0, 0.504);
  static const restWhole = Glyph(0xE4E3, 0.0, -0.54, 1.128, 0.036, 1.132);
  static const restHalf = Glyph(0xE4E4, 0.0, -0.008, 1.128, 0.568, 1.132);
  static const restQuarter = Glyph(0xE4E5, 0.004, -1.5, 1.08, 1.492, 1.08);
  static const rest8th = Glyph(0xE4E6, 0.0, -1.004, 0.988, 0.696, 1.0);
  static const rest16th = Glyph(0xE4E7, 0.0, -2.0, 1.28, 0.716, 1.28);
  static const rest32nd = Glyph(0xE4E8, 0.0, -2.0, 1.452, 1.704, 1.452);
  static const rest64th = Glyph(0xE4E9, 0.0, -3.012, 1.692, 1.72, 1.696);
  static const rest128th = Glyph(0xE4EA, 0.0, -3.0, 1.94, 2.756, 1.94);
  static const rest256th = Glyph(0xE4EB, 0.0, -4.0, 2.164, 2.784, 2.164);
  static const rest512th = Glyph(0xE4EC, 0.0, -4.0, 2.416, 3.776, 2.416);
  static const rest1024th = Glyph(0xE4ED, 0.0, -3.972, 2.672, 4.788, 2.672);
  static const flag8thUp = Glyph(0xE240, 0.0, -3.24, 1.056, 0.036, 1.056, stemUp: (0.0, -0.04));
  static const flag8thDown = Glyph(0xE241, 0.0, -0.056, 1.224, 3.232, 1.224, stemDown: (0.0, 0.132));
  static const flag16thUp = Glyph(0xE242, 0.0, -3.252, 1.116, 0.008, 1.116, stemUp: (0.0, -0.088));
  static const flag16thDown = Glyph(0xE243, 0.0, -0.036, 1.164, 3.248026, 1.168, stemDown: (0.0, 0.128));
  static const flag32ndUp = Glyph(0xE244, 0.0, -3.248, 1.044, 0.596, 1.048, stemUp: (0.0, 0.376));
  static const flag32ndDown = Glyph(0xE245, 0.0, -0.688, 1.092, 3.248, 1.096, stemDown: (0.0, -0.448));
  static const flag64thUp = Glyph(0xE246, 0.0, -3.248, 1.044, 1.388, 1.048, stemUp: (0.0, 1.172));
  static const flag64thDown = Glyph(0xE247, 0.0, -1.504, 1.092, 3.248, 1.1, stemDown: (0.0, -1.244));
  static const flag128thUp = Glyph(0xE248, 0.0, -3.248, 1.044, 2.132, 1.036, stemUp: (0.0, 1.9));
  static const flag256thUp = Glyph(0xE24A, 0.0, -3.248, 1.056, 2.816, 1.072, stemUp: (0.0, 2.592));
  static const flag256thDown = Glyph(0xE24B, 0.0, -3.004, 1.196, 3.252, 1.204, stemDown: (0.0, -2.812));
  static const flag512thUp = Glyph(0xE24C, 0.0, -3.248, 1.06, 3.564, 1.072, stemUp: (0.0, 3.324));
  static const flag512thDown = Glyph(0xE24D, 0.0, -3.756, 1.2, 3.248, 1.204, stemDown: (0.0, -3.608));
  static const flag1024thUp = Glyph(0xE24E, 0.0, -3.248, 1.06, 4.316, 1.088, stemUp: (0.0, 4.064));
  static const flag1024thDown = Glyph(0xE24F, 0.0, -4.808, 1.204, 2.972, 1.24, stemDown: (0.0, -4.684));
  static const flag128thDown = Glyph(0xE249, 0.0, -2.32, 1.092, 3.248, 1.1, stemDown: (0.0, -2.076));
  static const accidentalDoubleFlat = Glyph(0xE264, 0.0, -0.7, 1.644, 1.748, 1.652);
  static const accidentalFlat = Glyph(0xE260, 0.0, -0.7, 0.904, 1.756, 0.904);
  static const accidentalNatural = Glyph(0xE261, 0.0, -1.34, 0.672, 1.364, 0.672);
  static const accidentalSharp = Glyph(0xE262, 0.0, -1.392, 0.996, 1.4, 0.996);
  static const accidentalDoubleSharp = Glyph(0xE263, 0.0, -0.5, 0.988, 0.508, 1.0);
  static const augmentationDot = Glyph(0xE1E7, 0.0, -0.2, 0.4, 0.2, 0.4);
  static const brace = Glyph(0xE000, 0.0, -0.002531, 0.277415, 4.00244, 0.28);
  static const articAccentAbove = Glyph(0xE4A0, 0.0, 0.004, 1.356, 0.98, 1.356);
  static const articAccentBelow = Glyph(0xE4A1, 0.0, -0.976, 1.356, 0.0, 1.356);
  static const articStaccatoAbove = Glyph(0xE4A2, 0.0, 0.0, 0.336, 0.336, 0.336);
  static const articStaccatoBelow = Glyph(0xE4A3, 0.0, -0.336, 0.336, 0.0, 0.336);
  static const articTenutoAbove = Glyph(0xE4A4, -0.004, 0.0, 1.352, 0.192, 1.352);
  static const articTenutoBelow = Glyph(0xE4A5, -0.004, -0.192, 1.352, 0.0, 1.352);
  static const articStaccatissimoAbove = Glyph(0xE4A6, 0.004, -0.008, 0.4, 1.172, 0.408);
  static const articStaccatissimoBelow = Glyph(0xE4A7, 0.004, -1.18, 0.4, 0.0, 0.408);
  static const articMarcatoAbove = Glyph(0xE4AC, -0.004, -0.004, 0.94, 1.012, 0.944);
  static const articMarcatoBelow = Glyph(0xE4AD, -0.004, -1.016, 0.94, 0.0, 0.944);
  static const fermataAbove = Glyph(0xE4C0, 0.012, -0.012, 2.42, 1.316, 2.42);
  static const fermataBelow = Glyph(0xE4C1, 0.012, -1.328, 2.42, 0.0, 2.42);
  static const ornamentTrill = Glyph(0xE566, 0.0, -0.04, 2.084, 1.56, 2.084);
  static const ornamentMordent = Glyph(0xE56D, 0.004, -0.292, 2.916, 1.276, 2.916);
  static const ornamentShortTrill = Glyph(0xE56C, 0.0, 0.0, 2.9, 0.98, 2.92);
  static const ornamentTurn = Glyph(0xE567, 0.0, 0.0, 1.84, 0.872, 1.84);
  static const ornamentTurnInverted = Glyph(0xE568, -0.012, 0.0, 1.828, 0.872, 1.828);
  static const tuplet0 = Glyph(0xE880, 0.0, -0.032, 1.272, 1.5, 1.276);
  static const tuplet1 = Glyph(0xE881, 0.04, 0.0, 1.024, 1.488, 0.984);
  static const tuplet2 = Glyph(0xE882, 0.04, -0.024, 1.316, 1.5, 1.276);
  static const tuplet3 = Glyph(0xE883, 0.04, -0.032, 1.224, 1.5, 1.184);
  static const tuplet4 = Glyph(0xE884, 0.04, 0.0, 1.252, 1.488, 1.212);
  static const tuplet5 = Glyph(0xE885, 0.04, -0.032, 1.308, 1.492, 1.268);
  static const tuplet6 = Glyph(0xE886, 0.04, -0.032, 1.256, 1.5, 1.216);
  static const tuplet7 = Glyph(0xE887, 0.12, -0.016, 1.332, 1.488, 1.212);
  static const tuplet8 = Glyph(0xE888, 0.04, -0.032, 1.292, 1.5, 1.252);
  static const tuplet9 = Glyph(0xE889, 0.04, -0.032, 1.256, 1.5, 1.216);
  static const fingering0 = Glyph(0xED10, 0.08, -0.004, 0.94, 1.004, 1.02);
  static const fingering1 = Glyph(0xED11, 0.08, 0.0, 0.548, 1.016, 0.628);
  static const fingering2 = Glyph(0xED12, 0.08, -0.012, 0.888, 1.012, 0.968);
  static const fingering3 = Glyph(0xED13, 0.08, 0.0, 0.82, 1.008, 0.9);
  static const fingering4 = Glyph(0xED14, 0.08, 0.004, 0.864, 1.012, 0.944);
  static const fingering5 = Glyph(0xED15, 0.08, 0.0, 0.82, 1.032, 0.9);
  static const fingering6 = Glyph(0xED24, 0.08, 0.0, 0.864, 1.0, 0.948);
  static const fingering7 = Glyph(0xED25, 0.08, 0.0, 0.868, 0.98, 0.968);
  static const fingering8 = Glyph(0xED26, 0.08, 0.0, 0.848, 1.004, 0.924);
  static const fingering9 = Glyph(0xED27, 0.08, 0.0, 0.864, 1.0, 0.94);

  static const named = <String, Glyph>{
    'noteABlack': Glyph(0xE197, 0.0, -0.564, 1.432, 0.564, 1.432, stemUp: (1.432, 0.188), stemDown: (0.0, -0.188)),
    'noteAHalf': Glyph(0xE180, 0.0, -0.576, 1.444, 0.584, 1.444, stemUp: (1.44, 0.196), stemDown: (0.0, -0.188)),
    'noteAWhole': Glyph(0xE169, 0.0, -0.58, 1.944, 0.58, 1.944),
    'noteAFlatBlack': Glyph(0xE196, 0.0, -0.568, 1.432, 0.56, 1.432, stemUp: (1.432, 0.184), stemDown: (0.0, -0.192)),
    'noteAFlatHalf': Glyph(0xE17F, 0.0, -0.576, 1.444, 0.584, 1.444, stemUp: (1.444, 0.192), stemDown: (0.0, -0.188)),
    'noteAFlatWhole': Glyph(0xE168, 0.0, -0.584, 1.944, 0.576, 1.944),
    'noteASharpBlack': Glyph(0xE198, 0.0, -0.568, 1.432, 0.56, 1.432, stemUp: (1.432, 0.184), stemDown: (0.0, -0.192)),
    'noteASharpHalf': Glyph(0xE181, 0.0, -0.576, 1.444, 0.584, 1.444, stemUp: (1.444, 0.196), stemDown: (0.0, -0.188)),
    'noteASharpWhole': Glyph(0xE16A, 0.0, -0.584, 1.944, 0.576, 1.944),
    'noteBBlack': Glyph(0xE19A, 0.0, -0.564, 1.428, 0.564, 1.428, stemUp: (1.428, 0.188), stemDown: (0.0, -0.188)),
    'noteBHalf': Glyph(0xE183, 0.0, -0.576, 1.444, 0.584, 1.444, stemUp: (1.444, 0.196), stemDown: (0.0, -0.188)),
    'noteBWhole': Glyph(0xE16C, 0.0, -0.584, 1.944, 0.576, 1.944),
    'noteBFlatBlack': Glyph(0xE199, 0.0, -0.564, 1.428, 0.564, 1.428, stemUp: (1.428, 0.188), stemDown: (0.0, -0.188)),
    'noteBFlatHalf': Glyph(0xE182, 0.0, -0.576, 1.444, 0.584, 1.444, stemUp: (1.44, 0.196), stemDown: (0.0, -0.188)),
    'noteBFlatWhole': Glyph(0xE16B, 0.0, -0.584, 1.944, 0.576, 1.944),
    'noteBSharpBlack': Glyph(0xE19B, 0.0, -0.56, 1.428, 0.568, 1.428, stemUp: (1.428, 0.192), stemDown: (0.0, -0.184)),
    'noteBSharpHalf': Glyph(0xE184, 0.0, -0.576, 1.444, 0.584, 1.444, stemUp: (1.444, 0.196), stemDown: (0.0, -0.188)),
    'noteBSharpWhole': Glyph(0xE16D, 0.0, -0.584, 1.944, 0.576, 1.944),
    'noteCBlack': Glyph(0xE19D, 0.0, -0.56, 1.432, 0.568, 1.432, stemUp: (1.432, 0.192), stemDown: (0.0, -0.184)),
    'noteCHalf': Glyph(0xE186, 0.0, -0.576, 1.444, 0.584, 1.444, stemUp: (1.444, 0.196), stemDown: (0.0, -0.188)),
    'noteCWhole': Glyph(0xE16F, 0.0, -0.584, 1.944, 0.576, 1.944),
    'noteCFlatBlack': Glyph(0xE19C, 0.0, -0.564, 1.428, 0.564, 1.428, stemUp: (1.428, 0.188), stemDown: (0.0, -0.188)),
    'noteCFlatHalf': Glyph(0xE185, 0.0, -0.576, 1.444, 0.584, 1.44, stemUp: (1.44, 0.196), stemDown: (0.0, -0.188)),
    'noteCFlatWhole': Glyph(0xE16E, 0.0, -0.584, 1.944, 0.576, 1.944),
    'noteCSharpBlack': Glyph(0xE19E, 0.0, -0.56, 1.428, 0.568, 1.428, stemUp: (1.428, 0.192), stemDown: (0.0, -0.184)),
    'noteCSharpHalf': Glyph(0xE187, 0.0, -0.576, 1.444, 0.584, 1.444, stemUp: (1.444, 0.196), stemDown: (0.0, -0.188)),
    'noteCSharpWhole': Glyph(0xE170, 0.0, -0.584, 1.944, 0.576, 1.944),
    'noteDBlack': Glyph(0xE1A0, 0.0, -0.564, 1.428, 0.564, 1.428, stemUp: (1.428, 0.188), stemDown: (0.0, -0.188)),
    'noteDHalf': Glyph(0xE189, 0.0, -0.576, 1.444, 0.584, 1.444, stemUp: (1.444, 0.196), stemDown: (0.0, -0.188)),
    'noteDWhole': Glyph(0xE172, 0.0, -0.588, 1.944, 0.572, 1.944),
    'noteDFlatBlack': Glyph(0xE19F, 0.0, -0.564, 1.428, 0.564, 1.428, stemUp: (1.428, 0.188), stemDown: (0.0, -0.188)),
    'noteDFlatHalf': Glyph(0xE188, 0.0, -0.576, 1.444, 0.584, 1.444, stemUp: (1.44, 0.196), stemDown: (0.0, -0.188)),
    'noteDFlatWhole': Glyph(0xE171, 0.0, -0.588, 1.944, 0.572, 1.944),
    'noteDSharpBlack': Glyph(0xE1A1, 0.0, -0.564, 1.428, 0.564, 1.428, stemUp: (1.428, 0.188), stemDown: (0.0, -0.188)),
    'noteDSharpHalf': Glyph(0xE18A, 0.0, -0.576, 1.444, 0.584, 1.444, stemUp: (1.444, 0.196), stemDown: (0.0, -0.188)),
    'noteDSharpWhole': Glyph(0xE173, 0.0, -0.588, 1.944, 0.572, 1.944),
    'noteEBlack': Glyph(0xE1A3, 0.0, -0.564, 1.432, 0.564, 1.432, stemUp: (1.432, 0.188), stemDown: (0.0, -0.188)),
    'noteEHalf': Glyph(0xE18C, 0.0, -0.576, 1.444, 0.584, 1.444, stemUp: (1.44, 0.196), stemDown: (0.0, -0.188)),
    'noteEWhole': Glyph(0xE175, 0.0, -0.584, 1.944, 0.576, 1.944),
    'noteEFlatBlack': Glyph(0xE1A2, 0.0, -0.564, 1.428, 0.564, 1.428, stemUp: (1.428, 0.188), stemDown: (0.0, -0.188)),
    'noteEFlatHalf': Glyph(0xE18B, 0.0, -0.576, 1.444, 0.584, 1.444, stemUp: (1.44, 0.196), stemDown: (0.0, -0.188)),
    'noteEFlatWhole': Glyph(0xE174, 0.0, -0.584, 1.944, 0.576, 1.948),
    'noteESharpBlack': Glyph(0xE1A4, 0.0, -0.564, 1.428, 0.564, 1.428, stemUp: (1.428, 0.188), stemDown: (0.0, -0.188)),
    'noteESharpHalf': Glyph(0xE18D, 0.0, -0.576, 1.444, 0.584, 1.444, stemUp: (1.444, 0.196), stemDown: (0.0, -0.188)),
    'noteESharpWhole': Glyph(0xE176, 0.0, -0.584, 1.944, 0.576, 1.944),
    'noteFBlack': Glyph(0xE1A6, 0.0, -0.564, 1.432, 0.564, 1.432, stemUp: (1.432, 0.188), stemDown: (0.0, -0.188)),
    'noteFHalf': Glyph(0xE18F, 0.0, -0.58, 1.444, 0.58, 1.444, stemUp: (1.444, 0.196), stemDown: (0.0, -0.192)),
    'noteFWhole': Glyph(0xE178, 0.0, -0.584, 1.944, 0.576, 1.944),
    'noteFFlatBlack': Glyph(0xE1A5, 0.0, -0.56, 1.428, 0.568, 1.428, stemUp: (1.428, 0.192), stemDown: (0.0, -0.184)),
    'noteFFlatHalf': Glyph(0xE18E, 0.0, -0.58, 1.444, 0.58, 1.444, stemUp: (1.444, 0.192), stemDown: (0.0, -0.192)),
    'noteFFlatWhole': Glyph(0xE177, 0.0, -0.584, 1.944, 0.576, 1.944),
    'noteFSharpBlack': Glyph(0xE1A7, 0.0, -0.564, 1.428, 0.564, 1.428, stemUp: (1.428, 0.188), stemDown: (0.0, -0.188)),
    'noteFSharpHalf': Glyph(0xE190, 0.0, -0.58, 1.444, 0.58, 1.444, stemUp: (1.444, 0.192), stemDown: (0.0, -0.192)),
    'noteFSharpWhole': Glyph(0xE179, 0.0, -0.588, 1.944, 0.572, 1.944),
    'noteGBlack': Glyph(0xE1A9, 0.0, -0.56, 1.432, 0.568, 1.432, stemUp: (1.432, 0.192), stemDown: (0.0, -0.184)),
    'noteGHalf': Glyph(0xE192, -0.004, -0.576, 1.44, 0.584, 1.44, stemUp: (1.44, 0.196), stemDown: (0.0, -0.188)),
    'noteGWhole': Glyph(0xE17B, 0.0, -0.584, 1.944, 0.576, 1.944),
    'noteGFlatBlack': Glyph(0xE1A8, 0.0, -0.56, 1.432, 0.568, 1.432, stemUp: (1.432, 0.192), stemDown: (0.0, -0.184)),
    'noteGFlatHalf': Glyph(0xE191, 0.0, -0.58, 1.444, 0.58, 1.444, stemUp: (1.444, 0.192), stemDown: (0.0, -0.192)),
    'noteGFlatWhole': Glyph(0xE17A, 0.0, -0.584, 1.944, 0.576, 1.944),
    'noteGSharpBlack': Glyph(0xE1AA, 0.0, -0.564, 1.428, 0.564, 1.428, stemUp: (1.428, 0.188), stemDown: (0.0, -0.188)),
    'noteGSharpHalf': Glyph(0xE193, 0.0, -0.576, 1.444, 0.584, 1.444, stemUp: (1.444, 0.196), stemDown: (0.0, -0.188)),
    'noteGSharpWhole': Glyph(0xE17C, 0.0, -0.584, 1.944, 0.576, 1.944),
    'noteDoBlack': Glyph(0xE160, 0.0, -0.56, 1.432, 0.568, 1.432, stemUp: (1.432, 0.192), stemDown: (0.0, -0.184)),
    'noteDoHalf': Glyph(0xE158, 0.0, -0.58, 1.44, 0.58, 1.44, stemUp: (1.444, 0.196), stemDown: (0.0, -0.188)),
    'noteDoWhole': Glyph(0xE150, 0.0, -0.584, 1.944, 0.576, 1.944),
    'noteReBlack': Glyph(0xE161, 0.0, -0.56, 1.432, 0.568, 1.432, stemUp: (1.432, 0.192), stemDown: (0.0, -0.184)),
    'noteReHalf': Glyph(0xE159, 0.0, -0.576, 1.44, 0.584, 1.444, stemUp: (1.444, 0.196), stemDown: (0.0, -0.188)),
    'noteReWhole': Glyph(0xE151, 0.0, -0.584, 1.944, 0.576, 1.944),
    'noteMiBlack': Glyph(0xE162, 0.0, -0.556, 1.432, 0.572, 1.432, stemUp: (1.432, 0.196), stemDown: (0.0, -0.18)),
    'noteMiHalf': Glyph(0xE15A, 0.0, -0.576, 1.44, 0.584, 1.44, stemUp: (1.44, 0.192), stemDown: (0.0, -0.188)),
    'noteMiWhole': Glyph(0xE152, 0.0, -0.584, 1.944, 0.576, 1.944),
    'noteFaBlack': Glyph(0xE163, 0.0, -0.556, 1.432, 0.572, 1.432, stemUp: (1.432, 0.196), stemDown: (0.0, -0.18)),
    'noteFaHalf': Glyph(0xE15B, 0.0, -0.576, 1.44, 0.584, 1.44, stemUp: (1.44, 0.196), stemDown: (0.0, -0.188)),
    'noteFaWhole': Glyph(0xE153, 0.0, -0.584, 1.944, 0.576, 1.944),
    'noteSoBlack': Glyph(0xE164, 0.0, -0.556, 1.432, 0.572, 1.432, stemUp: (1.432, 0.196), stemDown: (0.0, -0.18)),
    'noteSoHalf': Glyph(0xE15C, 0.0, -0.576, 1.44, 0.584, 1.444, stemUp: (1.444, 0.196), stemDown: (0.0, -0.192)),
    'noteSoWhole': Glyph(0xE154, 0.0, -0.584, 1.944, 0.576, 1.944),
    'noteLaBlack': Glyph(0xE165, 0.0, -0.556, 1.432, 0.572, 1.432, stemUp: (1.432, 0.196), stemDown: (0.0, -0.18)),
    'noteLaHalf': Glyph(0xE15D, 0.0, -0.576, 1.44, 0.584, 1.444, stemUp: (1.444, 0.196), stemDown: (0.0, -0.192)),
    'noteLaWhole': Glyph(0xE155, 0.0, -0.584, 1.944, 0.576, 1.944),
    'noteSiBlack': Glyph(0xE167, 0.0, -0.556, 1.432, 0.572, 1.432, stemUp: (1.432, 0.196), stemDown: (0.0, -0.18)),
    'noteSiHalf': Glyph(0xE15F, 0.0, -0.576, 1.44, 0.584, 1.44, stemUp: (1.44, 0.196), stemDown: (0.0, -0.192)),
    'noteSiWhole': Glyph(0xE157, 0.0, -0.584, 1.944, 0.576, 1.948),
    'noteTiBlack': Glyph(0xE166, 0.0, -0.556, 1.432, 0.572, 1.432, stemUp: (1.432, 0.196), stemDown: (0.0, -0.18)),
    'noteTiHalf': Glyph(0xE15E, 0.0, -0.576, 1.44, 0.584, 1.44, stemUp: (1.444, 0.196), stemDown: (0.0, -0.192)),
    'noteTiWhole': Glyph(0xE156, 0.0, -0.584, 1.944, 0.576, 1.944),
  };
}
