import 'package:url_launcher/url_launcher.dart';
import 'logger_service.dart';

/// Opens [address] outside TVMax: in the app of that site if it is installed,
/// otherwise in the browser. False when the device has nothing to open it with,
/// as happens on many TVs.
Future<bool> openExternally(String address) async {
  try {
    return await launchUrl(Uri.parse(address), mode: LaunchMode.externalApplication);
  } catch (e) {
    LoggerService().warning('[Link] No se pudo abrir $address: $e');
    return false;
  }
}
