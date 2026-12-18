import "package:ciyue/services/lemma.dart";
import "package:flutter_test/flutter_test.dart";
import "package:http/http.dart" as http;
import "package:http/testing.dart";

void main() {
  group("lemma service address", () {
    test("needs http(s) and <word>", () {
      expect(isValidLemmaService(suggestedLemmaService), isTrue);
      expect(isValidLemmaService(""), isFalse);
      expect(isValidLemmaService("https://example.com/"), isFalse);
      expect(isValidLemmaService("ftp://example.com/<word>"), isFalse);
    });

    test("only single words are sent", () {
      expect(canLemmatize("Häuser"), isTrue);
      expect(canLemmatize("zu Hause"), isFalse);
      expect(canLemmatize(" "), isFalse);
      expect(canLemmatize("Haus."), isFalse);
      expect(canLemmatize("a" * 81), isFalse);
      expect(canLemmatize("E-Mail"), isTrue);
    });

    test("an answer counts only when it is one plain word", () {
      expect(parseLemmaResponse(200, "Haus\n"), "Haus");
      expect(parseLemmaResponse(404, "Haus"), isNull);
      expect(parseLemmaResponse(200, "<html>"), isNull);
      expect(parseLemmaResponse(200, ""), isNull);
      expect(parseLemmaResponse(200, "two words"), isNull);
    });
  });

  group("LemmaService", () {
    test("asks the service once per word and caches the answer", () async {
      final asked = <Uri>[];
      final service = LemmaService(
        client: MockClient((request) async {
          asked.add(request.url);
          return http.Response("Haus", 200);
        }),
        template: () => suggestedLemmaService,
      );
      expect(service.cached("Häuser"), isNull);
      final results = await Future.wait([
        service.lemmaOf("Häuser"),
        service.lemmaOf("Häuser"),
      ]);
      expect(results, ["Haus", "Haus"]);
      expect(await service.lemmaOf("Häuser"), "Haus");
      expect(service.cached("Häuser"), "Haus");
      expect(asked, hasLength(1));
      expect(asked.single.queryParameters, {"w": "Häuser", "d": "raw"});
    });

    test("falls back to the word when the service fails", () async {
      final service = LemmaService(
        client: MockClient((_) async => http.Response("<!doctype html>", 200)),
        template: () => suggestedLemmaService,
      );
      expect(await service.lemmaOf("ging"), "ging");
      expect(service.cached("ging"), isNull);

      final broken = LemmaService(
        client: MockClient((_) async => throw Exception("offline")),
        template: () => suggestedLemmaService,
      );
      expect(await broken.lemmaOf("ging"), "ging");
    });

    test("does nothing without an address", () async {
      var asked = false;
      final service = LemmaService(
        client: MockClient((_) async {
          asked = true;
          return http.Response("x", 200);
        }),
        template: () => "",
      );
      expect(service.enabled, isFalse);
      expect(await service.lemmaOf("Häuser"), "Häuser");
      expect(asked, isFalse);
    });
  });
}
