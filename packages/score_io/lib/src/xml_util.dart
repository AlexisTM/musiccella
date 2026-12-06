import 'package:xml/xml.dart';

import 'importer.dart';

XmlDocument parseXml(String text) {
  try {
    return XmlDocument.parse(text);
  } on XmlException catch (e) {
    throw ImportException('Invalid XML: ${e.message}');
  }
}

extension XmlRead on XmlElement {
  String get tag => name.local;
  XmlElement? child(String name) => getElement(name);
  Iterable<XmlElement> kids(String name) => childElements.where((e) => e.name.local == name);
  bool has(String name) => getElement(name) != null;
  String? txt(String name) => getElement(name)?.innerText.trim();
  int? intOf(String name) => parseIntLoose(txt(name));
  double? doubleOf(String name) => double.tryParse(txt(name) ?? '');
  String? attr(String name) => getAttribute(name);
  int? intAttr(String name) => parseIntLoose(getAttribute(name));
}

int? parseIntLoose(String? s) {
  if (s == null) return null;
  final t = s.trim();
  final i = int.tryParse(t);
  if (i != null) return i;
  final d = double.tryParse(t);
  return d?.round();
}
