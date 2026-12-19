import "dart:convert";
import "dart:io";

import "package:archive/archive.dart" show XZDecoder, XZEncoder;
import "package:ciyue/services/lemma.dart";
import "package:ciyue/services/lemma_table.dart";
import "package:crypto/crypto.dart";
import "package:flutter_test/flutter_test.dart";
import "package:http/http.dart" as http;
import "package:http/testing.dart";
import "package:path/path.dart" as p;

/// A list as the build tool writes it: sorted by UTF-8 bytes.
String _table(Map<String, String> pairs) {
  final lines = [
    for (final entry in pairs.entries)
      "${entry.key}\t${entry.value == entry.key ? "" : entry.value}",
  ];
  int byBytes(String a, String b) {
    final x = utf8.encode(a);
    final y = utf8.encode(b);
    for (var i = 0; i < x.length && i < y.length; i++) {
      if (x[i] != y[i]) return x[i] - y[i];
    }
    return x.length - y.length;
  }

  lines.sort(byBytes);
  return "${lines.join("\n")}\n";
}

const _sample = {
  "Haus": "Haus",
  "haus": "hausen",
  "Häuser": "Haus",
  "Häusern": "Haus",
  "ging": "gehen",
  "gegangen": "gehen",
  "besser": "gut",
  "Kinder": "Kind",
  "Straße": "Straße",
  "Straßen": "Straße",
  "E-Mails": "E-Mail",
};

void main() {
  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp("lemma-table-test-");
  });

  tearDown(() => temp.delete(recursive: true));

  Future<LemmaTable> write(String text) async {
    await File(p.join(temp.path, "de.tsv")).writeAsString(text);
    return LemmaTable.open(temp)!;
  }

  group("LemmaTable", () {
    test(
      "finds forms as written, then with the other capitalisation",
      () async {
        final table = await write(_table(_sample));
        expect(table.lookup("Häuser"), "Haus");
        expect(table.lookup("Haus"), "Haus");
        expect(table.lookup("haus"), "hausen");
        expect(table.lookup("Ging"), "gehen");
        expect(table.lookup("kinder"), "Kind");
        expect(table.lookup("Straßen"), "Straße");
        expect(table.lookup("E-Mails"), "E-Mail");
        expect(table.lookup("Baum"), isNull);
        expect(table.lookup("Zzz"), isNull);
        expect(table.lookup("Aaa"), isNull);
        table.close();
      },
    );

    test("binary search finds every line of a large list", () async {
      final pairs = <String, String>{};
      for (var i = 0; i < 20000; i++) {
        // Lines of different lengths, umlauts included.
        pairs["w${i.toRadixString(36)}${"ä" * (i % 7)}x"] = "L$i";
      }
      final table = await write(_table(pairs));
      for (final entry in pairs.entries) {
        expect(table.lookup(entry.key), entry.value, reason: entry.key);
      }
      expect(table.lookup("w0"), isNull);
      expect(table.lookup("zzz"), isNull);
      table.close();
    });

    test("is not there until downloaded", () {
      expect(LemmaTable.open(temp), isNull);
      expect(lemmaTableInstalled(temp), isFalse);
    });
  });

  group("installLemmaTable", () {
    final compressed = XZEncoder().encodeBytes(utf8.encode(_table(_sample)));
    final hash = sha256.convert(compressed).toString();

    test("downloads, checks and unpacks the list", () async {
      final seen = <int>[];
      await installLemmaTable(
        temp,
        client: MockClient((_) async => http.Response.bytes(compressed, 200)),
        sha256Hex: hash,
        onProgress: seen.add,
      );
      expect(seen.last, compressed.length);
      expect(lemmaTableInstalled(temp), isTrue);
      final table = LemmaTable.open(temp)!;
      expect(table.lookup("gegangen"), "gehen");
      table.close();

      await removeLemmaTable(temp);
      expect(lemmaTableInstalled(temp), isFalse);
    });

    test("rejects a file that does not match the checksum", () async {
      await expectLater(
        installLemmaTable(
          temp,
          client: MockClient((_) async => http.Response.bytes(compressed, 200)),
          sha256Hex: "0" * 64,
        ),
        throwsFormatException,
      );
      expect(lemmaTableInstalled(temp), isFalse);
    });

    test("rejects an error answer", () async {
      await expectLater(
        installLemmaTable(
          temp,
          client: MockClient((_) async => http.Response("gone", 404)),
          sha256Hex: hash,
        ),
        throwsA(isA<HttpException>()),
      );
      expect(lemmaTableInstalled(temp), isFalse);
    });
  });

  group("the list in the repository", () {
    final file = File("data/lemma/de.tsv.xz");

    test("matches the checksum and size the app expects", () {
      final bytes = file.readAsBytesSync();
      expect(bytes.length, lemmaTableDownloadBytes);
      expect(sha256.convert(bytes).toString(), lemmaTableSha256);
    });

    test("unpacks and answers common German forms", () async {
      final unpacked = XZDecoder().decodeBytes(file.readAsBytesSync());
      await File(p.join(temp.path, "de.tsv")).writeAsBytes(unpacked);
      final table = LemmaTable.open(temp)!;
      expect(table.lookup("Häuser"), "Haus");
      expect(table.lookup("ging"), "gehen");
      expect(table.lookup("Kinder"), "Kind");
      expect(table.lookup("besser"), "gut");
      expect(table.lookup("Haus"), "Haus");
      table.close();
    });
  });

  group("LemmaService with the list", () {
    test("answers from the list without asking the service", () async {
      final table = await write(_table(_sample));
      var asked = 0;
      final service = LemmaService(
        client: MockClient((_) async {
          asked++;
          return http.Response("Baum", 200);
        }),
        template: () => suggestedLemmaService,
        table: () => table,
      );
      expect(service.enabled, isTrue);
      expect(await service.lemmaOf("Häuser"), "Haus");
      expect(asked, 0);
      // A word the list lacks goes to the service.
      expect(await service.lemmaOf("Bäume"), "Baum");
      expect(asked, 1);
      table.close();
    });

    test("works without a service address", () async {
      final table = await write(_table(_sample));
      final service = LemmaService(
        client: MockClient((_) async => fail("no service set")),
        template: () => "",
        table: () => table,
      );
      expect(service.enabled, isTrue);
      expect(await service.lemmaOf("ging"), "gehen");
      expect(await service.lemmaOf("Bäume"), "Bäume");
      table.close();
    });
  });
}
