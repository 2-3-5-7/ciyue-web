// ciyue-web: a manual cloud copy of the web dictionary settings.
//
// Ciyue's automatic sync covers the word book and flashcards. The web
// dictionaries, presets and lemma settings are copied by hand instead:
// "upload" puts this device's whole snapshot (web_settings.dart) in the
// cloud folder, "download" makes this device hold exactly a snapshot from
// there. There is no merging, so nothing to resolve.
//
// Each upload is a new file in `sync/web-config/`, named by its time and
// the device that made it. The newest [keptWebConfigVersions] files stay
// (the latest and three older ones); older ones are deleted, so a bad
// upload can be undone by downloading an earlier version.

import "dart:convert";
import "dart:io";

import "package:ciyue/services/cloud_sync/coordinator.dart";
import "package:ciyue/services/cloud_sync/file_store.dart";
import "package:ciyue/services/cloud_sync/web_settings.dart";
import "package:path/path.dart" as p;

/// The latest upload plus three earlier ones.
const keptWebConfigVersions = 4;

const _prefix = "config-";
final _namePattern = RegExp(r"^config-(\d{13})-([A-Za-z0-9_-]{0,96})\.json$");

/// The device name as it goes into a file name: base64url, at most 48
/// bytes of UTF-8 so any name (Chinese included) fits every storage.
String _encodeDevice(String device) {
  var bytes = utf8.encode(device.trim());
  if (bytes.length > 48) {
    // Cut on a character boundary.
    var end = 48;
    while (end > 0 && (bytes[end] & 0xC0) == 0x80) {
      end--;
    }
    bytes = bytes.sublist(0, end);
  }
  return base64Url.encode(bytes).replaceAll("=", "");
}

String _decodeDevice(String encoded) {
  try {
    return utf8.decode(base64Url.decode(base64Url.normalize(encoded)));
  } on FormatException {
    return "";
  }
}

/// One uploaded snapshot in the cloud folder.
class WebConfigVersion {
  final String path;

  /// When it was uploaded.
  final DateTime time;

  /// The name of the device that uploaded it. Only shown, never used to
  /// tell devices apart.
  final String device;

  const WebConfigVersion({
    required this.path,
    required this.time,
    required this.device,
  });

  /// Reads a version from a file name, or null for other files.
  static WebConfigVersion? fromEntry(CloudFileEntry entry) {
    if (entry.isDirectory) return null;
    final match = _namePattern.firstMatch(entry.name);
    if (match == null) return null;
    return WebConfigVersion(
      path: entry.path,
      time: DateTime.fromMillisecondsSinceEpoch(
        int.parse(match.group(1)!),
        isUtc: true,
      ),
      device: _decodeDevice(match.group(2)!),
    );
  }
}

/// Uploads and downloads snapshots in one cloud folder.
class WebConfigCloud {
  final CloudFileStore fileStore;
  final String remoteRoot;
  final WebSettingsSource source;

  /// This device's name, shown with its uploads.
  final String device;
  final DateTime Function() clock;

  WebConfigCloud({
    required this.fileStore,
    required this.remoteRoot,
    required this.source,
    required this.device,
    DateTime Function()? clock,
  }) : clock = clock ?? DateTime.now;

  String get _directory => p.posix.join(
    normalizeCloudSyncRemoteRoot(remoteRoot),
    "sync",
    "web-config",
  );

  /// The versions in the cloud, newest first.
  Future<List<WebConfigVersion>> versions() async {
    await fileStore.ensureDirectory(_directory);
    final found = [
      for (final entry in await fileStore.listDirectory(_directory))
        ?WebConfigVersion.fromEntry(entry),
    ];
    found.sort((a, b) => b.time.compareTo(a.time));
    return found;
  }

  /// Puts this device's settings in the cloud as the newest version and
  /// deletes all but the newest [keptWebConfigVersions].
  Future<WebConfigVersion> upload() async {
    final settings = await source.read();
    final time = clock().toUtc();
    final name =
        "$_prefix${time.millisecondsSinceEpoch}-${_encodeDevice(device)}.json";
    final path = p.posix.join(_directory, name);
    await fileStore.ensureDirectory(_directory);
    final temporary = await Directory.systemTemp.createTemp("ciyue-web-up-");
    try {
      final file = File(p.join(temporary.path, name));
      await file.writeAsString(
        jsonEncode({
          "format": "ciyue-web-config",
          "version": 1,
          "uploadedAt": time.toIso8601String(),
          "device": device,
          "settings": settings,
        }),
        flush: true,
      );
      await fileStore.uploadFile(path, file);
    } finally {
      await temporary.delete(recursive: true);
    }
    final all = await versions();
    for (final old in all.skip(keptWebConfigVersions)) {
      await fileStore.deleteFile(old.path);
    }
    return WebConfigVersion(path: path, time: time, device: device.trim());
  }

  /// The settings stored in [version].
  Future<Map<String, Map<String, dynamic>>> read(
    WebConfigVersion version,
  ) async {
    final temporary = await Directory.systemTemp.createTemp("ciyue-web-dl-");
    try {
      final file = File(p.join(temporary.path, "config.json"));
      await fileStore.downloadFile(version.path, file);
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map || decoded["format"] != "ciyue-web-config") {
        throw const FormatException("Not a web dictionary configuration");
      }
      final settings = decoded["settings"];
      if (settings is! Map) return {};
      return {
        for (final entry in settings.entries)
          if (entry.value is Map)
            entry.key.toString(): (entry.value as Map).cast<String, dynamic>(),
      };
    } finally {
      await temporary.delete(recursive: true);
    }
  }

  /// What downloading [snapshot] would delete on this device.
  Future<List<String>> removedBy(
    Map<String, Map<String, dynamic>> snapshot,
  ) async => webSettingsRemovedBy(snapshot, await source.read());

  /// Makes this device hold exactly [snapshot]. Returns whether anything
  /// changed.
  Future<bool> apply(Map<String, Map<String, dynamic>> snapshot) async =>
      source.apply(exactWebSettingsTarget(snapshot, await source.read()));
}
