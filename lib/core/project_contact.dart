import 'package:url_launcher/url_launcher.dart';

/// The website's project office accepts briefs in WhatsApp.
Uri? projectContactUri(String number, String brief) {
  if (!RegExp(r'^[1-9][0-9]{9,14}$').hasMatch(number)) return null;
  return Uri.https('wa.me', '/$number', {'text': brief});
}

Future<bool> openProjectContact(String number, String brief) async {
  final contact = projectContactUri(number, brief);
  return contact != null &&
      await launchUrl(contact, mode: LaunchMode.externalApplication);
}
