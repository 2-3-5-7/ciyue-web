// ciyue-web: the name a device shows with its uploads of the web
// dictionary settings. Only shown, never used to tell devices apart; kept
// in this device's preferences, not in the uploaded settings.

import "dart:io";

import "package:ciyue/core/app_globals.dart";
import "package:device_info_plus/device_info_plus.dart";

const webConfigDeviceNamePrefsKey = "webConfigDeviceName";

/// The name set in settings, or the model (phone, tablet) or computer
/// name when none is set.
Future<String> webConfigDeviceName() async {
  try {
    final saved = prefs.getString(webConfigDeviceNamePrefsKey)?.trim() ?? "";
    if (saved.isNotEmpty) return saved;
  } on Object {
    // Preferences are not set up in some tests.
  }
  return defaultWebConfigDeviceName();
}

Future<void> setWebConfigDeviceName(String name) async {
  final trimmed = name.trim();
  if (trimmed.isEmpty) {
    await prefs.remove(webConfigDeviceNamePrefsKey);
  } else {
    await prefs.setString(webConfigDeviceNamePrefsKey, trimmed);
  }
}

/// The phone or tablet model on Android and iOS, the computer name
/// elsewhere.
Future<String> defaultWebConfigDeviceName() async {
  try {
    final info = DeviceInfoPlugin();
    if (Platform.isAndroid) {
      final android = await info.androidInfo;
      final brand = android.manufacturer.trim();
      final model = android.model.trim();
      if (model.isEmpty) return brand;
      return model.toLowerCase().startsWith(brand.toLowerCase()) ||
              brand.isEmpty
          ? model
          : "$brand $model";
    }
    if (Platform.isIOS) return (await info.iosInfo).name;
    if (Platform.isMacOS) return (await info.macOsInfo).computerName;
    if (Platform.isWindows) return (await info.windowsInfo).computerName;
    if (Platform.isLinux) {
      final linux = await info.linuxInfo;
      return Platform.localHostname.isNotEmpty
          ? Platform.localHostname
          : linux.prettyName;
    }
  } on Object catch (e) {
    talker.warning("No device name: $e");
  }
  return Platform.operatingSystem;
}
