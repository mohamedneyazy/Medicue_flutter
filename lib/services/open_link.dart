import 'package:url_launcher/url_launcher.dart';

/// Opens [link] in another app: a web page in the browser, a `tel:` number in the
/// phone's dialler, where the user still has to press call. False when no app on
/// the phone can. Tests put their own function here.
Future<bool> Function(Uri link) openOutside = (link) async {
  try {
    return await launchUrl(link, mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
};
