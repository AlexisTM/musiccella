const feedbackAddress = 'musiccella@aukmind.com';

/// The mail feedback opens with. Only says which app wrote it: nothing about the player goes in.
Uri feedbackMail({required String version, required String platform}) {
  const prompt = 'What would you like to tell us?';
  final body = '$prompt\n\n\n--\nMusiccella $version · $platform';
  // Built by hand: Uri's own query encoding writes spaces as "+", which mail apps show as is.
  return Uri.parse(
    'mailto:$feedbackAddress?subject=${Uri.encodeComponent('Musiccella feedback ($version)')}&body=${Uri.encodeComponent(body)}',
  );
}
