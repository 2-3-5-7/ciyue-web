// ciyue-web: German base forms looked up on the device.
//
// The list is simplemma's German dictionary (data/lemma/README.md), about
// 850,000 sorted "form<TAB>lemma" lines. It is downloaded on request, not
// shipped with the app, and read straight from the file by binary search,
// so it costs about 22 MB of storage and almost no memory. Words it does
// not know still go to the lemma service, when one is set.

import "dart:convert";
import "dart:io";
import "dart:isolate";
import "dart:typed_data";

import "package:archive/archive.dart" show XZDecoder;
import "package:crypto/crypto.dart";
import "package:http/http.dart" as http;
import "package:path/path.dart" as p;

/// Where the list is downloaded from: the file in this fork's repository.
const lemmaTableUrl =
    "https://raw.githubusercontent.com/2-3-5-7/ciyue-web/main/data/lemma/de.tsv.xz";

/// SHA-256 of the downloaded (compressed) file.
const lemmaTableSha256 =
    "aa3d7a784d3f7656a1524f452ddbec9999577dd73df30b33f28135bd849ef852";

/// Compressed size, for the download button.
const lemmaTableDownloadBytes = 2615612;

const _fileName = "de.tsv";
const _window = 512;
const _tab = 9;
const _newline = 10;

/// The German list in [directory], once it is there.
class LemmaTable {
  final RandomAccessFile _file;
  final int _length;

  LemmaTable._(this._file, this._length);

  /// Opens the list in [directory], or returns null when it is not there.
  static LemmaTable? open(Directory directory) {
    final file = File(p.join(directory.path, _fileName));
    if (!file.existsSync()) return null;
    final handle = file.openSync();
    return LemmaTable._(handle, handle.lengthSync());
  }

  void close() => _file.closeSync();

  /// The base form of [word] as simplemma's dictionary lookup gives it:
  /// the word as written first, then with the other capitalisation. Null
  /// when the list does not know the word.
  String? lookup(String word) {
    final token = word.trim();
    if (token.isEmpty) return null;
    return _find(token) ?? _find(_otherCase(token));
  }

  static String _otherCase(String token) {
    final first = token.substring(0, 1);
    final startsUpper =
        first != first.toLowerCase() && first == first.toUpperCase();
    if (startsUpper) return token.toLowerCase();
    return first.toUpperCase() + token.substring(1).toLowerCase();
  }

  String? _find(String token) {
    final key = utf8.encode(token);
    var low = 0;
    var high = _length;
    while (low < high) {
      final middle = (low + high) ~/ 2;
      final start = _lineStart(middle, low);
      final line = _read(start, _window);
      var end = line.indexOf(_newline);
      if (end < 0) end = line.length;
      var tab = line.indexOf(_tab);
      if (tab < 0 || tab > end) tab = end;
      final order = _compare(key, line, tab);
      if (order == 0) {
        final lemma = utf8.decode(
          line.sublist(tab + 1 < end ? tab + 1 : end, end),
        );
        return lemma.isEmpty ? token : lemma;
      }
      if (order < 0) {
        high = start;
      } else {
        low = start + end + 1;
      }
    }
    return null;
  }

  /// The start of the line holding byte [position]; never before [floor],
  /// which is always a line start.
  int _lineStart(int position, int floor) {
    final from = position - _window < floor ? floor : position - _window;
    final before = _read(from, position - from);
    final newline = before.lastIndexOf(_newline);
    return newline < 0 ? from : from + newline + 1;
  }

  Uint8List _read(int position, int count) {
    if (count <= 0) return Uint8List(0);
    _file.setPositionSync(position);
    return _file.readSync(count);
  }

  static int _compare(List<int> key, Uint8List line, int length) {
    final shorter = key.length < length ? key.length : length;
    for (var i = 0; i < shorter; i++) {
      if (key[i] != line[i]) return key[i] - line[i];
    }
    return key.length - length;
  }
}

/// Whether the list is in [directory].
bool lemmaTableInstalled(Directory directory) =>
    File(p.join(directory.path, _fileName)).existsSync();

/// Downloads, checks and unpacks the list into [directory].
///
/// [onProgress] gets the bytes received so far. Throws when the download
/// fails or the file is not the expected one; a half-finished download
/// never replaces a working list.
Future<void> installLemmaTable(
  Directory directory, {
  http.Client? client,
  void Function(int received)? onProgress,
  String url = lemmaTableUrl,
  String sha256Hex = lemmaTableSha256,
}) async {
  final httpClient = client ?? http.Client();
  try {
    final response = await httpClient.send(http.Request("GET", Uri.parse(url)));
    if (response.statusCode != 200) {
      throw HttpException("HTTP ${response.statusCode}", uri: Uri.parse(url));
    }
    final builder = BytesBuilder(copy: false);
    await for (final chunk in response.stream) {
      builder.add(chunk);
      onProgress?.call(builder.length);
    }
    final compressed = builder.takeBytes();
    if (sha256.convert(compressed).toString() != sha256Hex) {
      throw const FormatException("The word list did not match its checksum");
    }
    final unpacked = await Isolate.run(
      () => XZDecoder().decodeBytes(compressed),
    );
    await directory.create(recursive: true);
    final target = File(p.join(directory.path, _fileName));
    final temporary = File("${target.path}.part");
    await temporary.writeAsBytes(unpacked, flush: true);
    await temporary.rename(target.path);
  } finally {
    if (client == null) httpClient.close();
  }
}

/// Deletes the list from [directory].
Future<void> removeLemmaTable(Directory directory) async {
  final file = File(p.join(directory.path, _fileName));
  if (await file.exists()) await file.delete();
}
