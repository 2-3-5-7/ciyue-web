import "package:ciyue/repositories/dictionary_presets.dart";
import "package:ciyue/viewModels/dictionary_presets.dart";
import "package:flutter_test/flutter_test.dart";

void main() {
  const wordsEn = PresetRule(
    auto: true,
    kind: PresetTextKind.word,
    language: "en",
  );
  const sentences = PresetRule(auto: true, kind: PresetTextKind.sentence);
  const wordsDe = PresetRule(
    auto: true,
    kind: PresetTextKind.word,
    language: "de",
  );

  group("PresetRule", () {
    test("fits by kind and study language", () {
      expect(wordsEn.fits("house", "en"), isTrue);
      expect(wordsEn.fits("house", "de"), isFalse);
      expect(wordsEn.fits("I am going home now.", "en"), isFalse);
      expect(sentences.fits("I am going home now.", "de"), isTrue);
      expect(sentences.fits("Haus", "de"), isFalse);
    });

    test("a rule without automatic switching never fits", () {
      expect(const PresetRule().fits("house", "en"), isFalse);
    });

    test("rules survive encoding, and damaged text reads as none", () {
      final rules = {1: wordsEn, 4: sentences};
      expect(decodePresetRules(encodePresetRules(rules)), rules);
      expect(decodePresetRules("{oops"), isEmpty);
      expect(decodePresetRules(null), isEmpty);
      expect(decodePresetRules('{"x": {}, "2": 5}'), isEmpty);
    });
  });

  group("pickPresetGroup", () {
    final rules = {1: wordsEn, 2: wordsDe, 3: sentences};
    int? pick(String text, int current, String language) => pickPresetGroup(
      text: text,
      groupIds: const [0, 1, 2, 3],
      currentGroupId: current,
      rules: rules,
      studyLanguage: language,
    );

    test("moves to the first preset that fits", () {
      expect(pick("house", 0, "en"), 1);
      expect(pick("Haus", 0, "de"), 2);
      expect(pick("Wo ist der Bahnhof?", 1, "de"), 3);
    });

    test("stays when the current preset fits or nothing fits", () {
      expect(pick("house", 1, "en"), isNull);
      expect(pick("casa", 0, "es"), isNull);
      expect(pick("  ", 0, "en"), isNull);
    });
  });

  group("WebDictionaryLoadGate", () {
    test("no limit lets every page load", () {
      final gate = WebDictionaryLoadGate();
      expect(gate.request("a"), isTrue);
      expect(gate.request("b"), isTrue);
      expect(gate.request("c"), isTrue);
    });

    test("over the limit a page waits until another leaves", () {
      final gate = WebDictionaryLoadGate()..limit = 1;
      expect(gate.request("a"), isTrue);
      expect(gate.request("b"), isFalse);
      expect(gate.request("c"), isFalse);
      var notified = 0;
      gate.addListener(() => notified++);
      gate.leave("a");
      expect(notified, 1);
      // Waiting pages load in the order they asked.
      expect(gate.request("c"), isFalse);
      expect(gate.request("b"), isTrue);
    });

    test("a page loaded by hand goes past the limit", () {
      final gate = WebDictionaryLoadGate()..limit = 1;
      gate.request("a");
      expect(gate.request("b"), isFalse);
      gate.force("b");
      expect(gate.request("b"), isTrue);
      expect(gate.request("a"), isTrue);
    });
  });
}
