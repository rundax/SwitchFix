import Carbon
import Foundation
import Core
import Dictionary

DictionaryLoader.shared.enableTextFallbackForTesting()

// Simple test runner — no XCTest dependency required
var passed = 0
var failed = 0

func assert(_ condition: Bool, _ message: String, file: String = #file, line: Int = #line) {
    if condition {
        passed += 1
    } else {
        failed += 1
        print("  FAIL: \(message) (\(file):\(line))")
    }
}

func check(_ condition: Bool, _ message: String, file: String = #file, line: Int = #line) {
    assert(condition, message, file: file, line: line)
}

func assertEqual<T: Equatable>(_ a: T, _ b: T, _ message: String = "", file: String = #file, line: Int = #line) {
    if a == b {
        passed += 1
    } else {
        failed += 1
        print("  FAIL: expected \(b), got \(a). \(message) (\(file):\(line))")
    }
}

func runSuite(_ name: String, _ block: () -> Void) {
    print("--- \(name) ---")
    fflush(stdout)
    block()
    fflush(stdout)
}

func dictionaryPath(for language: Language) -> String {
    let root = FileManager.default.currentDirectoryPath
    return "\(root)/Sources/Dictionary/Resources/\(language.rawValue).txt"
}

func forEachDictionaryWord(language: Language, _ block: @escaping (String) -> Void) {
    let path = dictionaryPath(for: language)
    guard let content = try? String(contentsOfFile: path, encoding: .utf8) else {
        print("  WARN: could not read dictionary at \(path)")
        return
    }

    content.enumerateLines { line, _ in
        let word = line.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !word.isEmpty {
            block(word)
        }
    }
}

// =============================================================================
// LayoutMapper Tests
// =============================================================================

runSuite("LayoutMapper: EN → RU") {
    assertEqual(LayoutMapper.convert("ghbdtn", from: .english, to: .russian), "привет")
    assertEqual(LayoutMapper.convert("hello", from: .english, to: .russian), "руддщ")
    assertEqual(LayoutMapper.convert("Ghbdtn", from: .english, to: .russian), "Привет")
}

runSuite("LayoutMapper: RU → EN") {
    assertEqual(LayoutMapper.convert("руддщ", from: .russian, to: .english), "hello")
    assertEqual(LayoutMapper.convert("привет", from: .russian, to: .english), "ghbdtn")
}

runSuite("LayoutMapper: EN → UK") {
    assertEqual(LayoutMapper.convert("ghbdsn", from: .english, to: .ukrainian), "привіт")
}

runSuite("LayoutMapper: UK → EN") {
    assertEqual(LayoutMapper.convert("привіт", from: .ukrainian, to: .english), "ghbdsn")
    assertEqual(LayoutMapper.convert("пшерги", from: .ukrainian, to: .english), "github")
}

runSuite("LayoutMapper: codex EN ↔ UK") {
    assertEqual(LayoutMapper.convert("codex", from: .english, to: .ukrainian), "сщвуч")
    assertEqual(LayoutMapper.convert("сщвуч", from: .ukrainian, to: .english), "codex")
}

runSuite("LayoutMapper: Ukrainian variants") {
    assertEqual(
        LayoutMapper.convert(
            "seems",
            from: .english,
            to: .ukrainian,
            ukrainianFromVariant: .standard,
            ukrainianToVariant: .standard
        ),
        "іууьі",
        "standard Ukrainian should map 'seems' to 'іууьі'"
    )
    assertEqual(
        LayoutMapper.convert(
            "seems",
            from: .english,
            to: .ukrainian,
            ukrainianFromVariant: .standard,
            ukrainianToVariant: .legacy
        ),
        "иууьи",
        "legacy Ukrainian should map 'seems' to 'иууьи'"
    )
    assertEqual(
        LayoutMapper.convert(
            "иууьи",
            from: .ukrainian,
            to: .english,
            ukrainianFromVariant: .legacy,
            ukrainianToVariant: .standard
        ),
        "seems",
        "legacy Ukrainian text should map back to English correctly"
    )
}

runSuite("LayoutMapper: Same layout") {
    assertEqual(LayoutMapper.convert("hello", from: .english, to: .english), "hello")
}

runSuite("LayoutMapper: Alternatives") {
    let results = LayoutMapper.convertToAlternatives("ghbdtn", from: .english)
    assert(results.contains(where: { $0.0 == .russian && $0.1 == "привет" }), "alternatives should include russian 'привет'")
}

runSuite("LayoutMapper: Special chars EN→RU") {
    assertEqual(LayoutMapper.convert(";", from: .english, to: .russian), "ж")
    assertEqual(LayoutMapper.convert("'", from: .english, to: .russian), "э")
    assertEqual(LayoutMapper.convert("`", from: .english, to: .russian), "ё")
}

runSuite("LayoutMapper: Special chars EN→UK") {
    assertEqual(LayoutMapper.convert("'", from: .english, to: .ukrainian), "є")
    assertEqual(LayoutMapper.convert("]", from: .english, to: .ukrainian), "ї")
    assertEqual(LayoutMapper.convert("`", from: .english, to: .ukrainian), "ґ")
}

runSuite("LayoutMapper: Unmapped chars preserved") {
    assertEqual(LayoutMapper.convert("hello123", from: .english, to: .russian), "руддщ123")
}

// =============================================================================
// BloomFilter Tests
// =============================================================================

runSuite("BloomFilter: Basic insert and lookup") {
    let bf = BloomFilter(expectedItems: 1000)
    bf.insert("hello")
    bf.insert("world")
    bf.insert("test")
    assert(bf.mightContain("hello"), "should contain 'hello'")
    assert(bf.mightContain("world"), "should contain 'world'")
    assert(bf.mightContain("test"), "should contain 'test'")
}

runSuite("BloomFilter: No false negatives") {
    let bf = BloomFilter(expectedItems: 5000)
    let words = ["apple", "banana", "cherry", "date", "elderberry",
                 "fig", "grape", "honeydew", "kiwi", "lemon",
                 "mango", "nectarine", "orange", "papaya", "quince"]
    for w in words { bf.insert(w) }
    var allFound = true
    for w in words {
        if !bf.mightContain(w) {
            allFound = false
            break
        }
    }
    assert(allFound, "all inserted words must be found (no false negatives)")
}

runSuite("BloomFilter: False positive rate") {
    let bf = BloomFilter(expectedItems: 1000, falsePositiveRate: 0.01)
    // Insert 1000 words
    for i in 0..<1000 {
        bf.insert("word_\(i)")
    }
    // Test 10000 words that were NOT inserted
    var falsePositives = 0
    for i in 1000..<11000 {
        if bf.mightContain("other_\(i)") {
            falsePositives += 1
        }
    }
    let fpRate = Double(falsePositives) / 10000.0
    assert(fpRate < 0.02, "false positive rate should be < 2%, got \(fpRate * 100)%")
    print("  (FP rate: \(String(format: "%.2f", fpRate * 100))%)")
}

runSuite("BloomFilter: Memory usage") {
    let bf = BloomFilter(expectedItems: 50_000, falsePositiveRate: 0.01)
    let memKB = bf.memoryUsage / 1024
    assert(memKB < 700, "memory for 50K words should be < 700KB, got \(memKB)KB")
    print("  (Memory: \(memKB)KB)")
}

// =============================================================================
// WordValidator Tests
// =============================================================================

runSuite("WordValidator: Short words whitelist") {
    let wv = WordValidator.shared
    assert(!wv.isValidWord("ab", language: .english), "unknown 2-char words should be rejected")
    assert(wv.isValidWord("я", language: .russian), "common 1-char words should be allowed")
    assert(wv.isValidWord("бы", language: .russian), "common 2-char words should be allowed")
    assert(wv.isValidWord("як", language: .ukrainian), "common 2-char words should be allowed")
    assert(wv.isValidWord("би", language: .ukrainian), "'би' should be allowed in Ukrainian")
    assert(wv.isValidWord("б", language: .ukrainian), "'б' should be allowed in Ukrainian")
    assert(wv.isValidWord("а", language: .ukrainian), "'а' should be allowed in Ukrainian")
    assert(wv.isValidWord("а", language: .russian), "'а' should be allowed in Russian")
}

runSuite("WordValidator: URL patterns skipped") {
    let wv = WordValidator.shared
    assert(!wv.isValidWord("https://example.com", language: .english), "URLs should be skipped")
    assert(!wv.isValidWord("www.test.com", language: .english), "URLs should be skipped")
}

runSuite("WordValidator: Email patterns skipped") {
    let wv = WordValidator.shared
    assert(!wv.isValidWord("user@example.com", language: .english), "emails should be skipped")
}

runSuite("WordValidator: Pure numbers skipped") {
    let wv = WordValidator.shared
    assert(!wv.isValidWord("12345", language: .english), "numbers should be skipped")
}

runSuite("WordValidator: camelCase skipped") {
    let wv = WordValidator.shared
    assert(!wv.isValidWord("camelCase", language: .english), "camelCase should be skipped")
}

runSuite("WordValidator: Valid English words") {
    let wv = WordValidator.shared
    assert(wv.isValidWord("hello", language: .english), "'hello' should be valid in English")
    assert(wv.isValidWord("world", language: .english), "'world' should be valid in English")
    assert(wv.isValidWord("the", language: .english), "'the' should be valid in English")
    assert(wv.isValidWord("seems", language: .english), "'seems' should be valid in English")
    assert(wv.isValidWord("after", language: .english), "'after' should be valid in English")
    assert(wv.isValidWord("expected", language: .english), "'expected' should be valid in English")
    assert(wv.isValidWord("keys", language: .english), "'keys' should be valid in English")
    assert(wv.isValidWord("remove", language: .english), "'remove' should be valid in English")
    assert(wv.isValidWord("removes", language: .english), "'removes' should be valid in English")
    assert(wv.isValidWord("removing", language: .english), "'removing' should be valid in English")
    assert(wv.isValidWord("removed", language: .english), "'removed' should be valid in English")
    assert(wv.isValidWord("changes", language: .english), "'changes' should be valid in English")
    assert(wv.isValidWord("changing", language: .english), "'changing' should be valid in English")
    assert(wv.isValidWord("wholes", language: .english), "'wholes' should be valid in English")
    assert(wv.isValidWord("files", language: .english), "'files' should be valid in English")
    assert(wv.isValidWord("users", language: .english), "'users' should be valid in English")
    assert(wv.isValidWord("lines", language: .english), "'lines' should be valid in English")
    assert(wv.isValidWord("checks", language: .english), "'checks' should be valid in English")
    assert(wv.isValidWord("checking", language: .english), "'checking' should be valid in English")
    assert(wv.isValidWord("typed", language: .english), "'typed' should be valid in English")
    assert(wv.isValidWord("llm", language: .english), "'llm' should be valid in English")
    assert(wv.isValidWord("llms", language: .english), "'llms' should be valid in English")
    assert(wv.isValidWord("LLM", language: .english), "'LLM' should be valid in English")
    assert(wv.isValidWord("replace", language: .english), "'replace' should be valid in English")
    assert(wv.isValidWord("replaces", language: .english), "'replaces' should be valid in English")
    assert(wv.isValidWord("replaced", language: .english), "'replaced' should be valid in English")
    assert(wv.isValidWord("replacing", language: .english), "'replacing' should be valid in English")
    assert(wv.isValidWord("gsd", language: .english), "'gsd' should be valid in English")
    assert(wv.isValidWord("GSD", language: .english), "'GSD' should be valid in English")
    assert(wv.isValidWord("vs", language: .english), "'vs' should be valid in English")
    assert(wv.isValidWord("VS", language: .english), "'VS' should be valid in English")
}

runSuite("WordValidator: English contractions") {
    let wv = WordValidator.shared
    assert(wv.isValidWord("doesn't", language: .english), "'doesn't' should be valid in English")
    assert(wv.isValidWord("we're", language: .english), "'we're' should be valid in English")
}

runSuite("WordValidator: Valid Russian words") {
    let wv = WordValidator.shared
    assert(wv.isValidWord("привет", language: .russian), "'привет' should be valid in Russian")
    assert(wv.isValidWord("мир", language: .russian), "'мир' should be valid in Russian")
}

runSuite("WordValidator: Valid Ukrainian words") {
    let wv = WordValidator.shared
    assert(wv.isValidWord("привіт", language: .ukrainian), "'привіт' should be valid in Ukrainian")
    assert(wv.isValidWord("світ", language: .ukrainian), "'світ' should be valid in Ukrainian")
    assert(wv.isValidWord("подивимось", language: .ukrainian), "'подивимось' should be valid in Ukrainian")
}

runSuite("WordValidator: Ukrainian vs Russian names") {
    let wv = WordValidator.shared
    assert(wv.isValidWord("андрій", language: .ukrainian), "'андрій' should be valid in Ukrainian")
    assert(!wv.isValidWord("андрей", language: .ukrainian), "'андрей' should NOT be valid in Ukrainian")
}

runSuite("WordValidator: Invalid cross-language") {
    let wv = WordValidator.shared
    assert(!wv.isValidWord("ghbdtn", language: .english), "'ghbdtn' should NOT be valid in English")
    assert(!wv.isValidWord("руддщ", language: .russian), "'руддщ' should NOT be valid in Russian")
}

runSuite("WordValidator: Script mismatch rejected") {
    let wv = WordValidator.shared
    assert(!wv.isValidWord("феефсрштп", language: .english), "Cyrillic word should NOT be valid in English")
    assert(!wv.isValidWord("hello", language: .ukrainian), "Latin word should NOT be valid in Ukrainian")
}

runSuite("WordValidator: Short false positives avoided") {
    let wv = WordValidator.shared
    assert(!wv.isValidWord("дуе", language: .ukrainian), "'дуе' should NOT be treated as valid Ukrainian word")
    assert(!wv.isExactWord("фаеук", language: .ukrainian), "'фаеук' should NOT be an exact Ukrainian dictionary word")
}

runSuite("WordValidator: Short word suggestions") {
    let wv = WordValidator.shared
    let result = wv.validate("чі", language: .ukrainian, allowSuggestion: true)
    assert(result.isValid && result.correctedWord == "чи", "should suggest 'чи' for 'чі'")
}

// =============================================================================
// LayoutDetector Tests
// =============================================================================

// Helper: Mock delegate that captures detection results
class MockDetectorDelegate: LayoutDetectorDelegate {
    var results: [DetectionResult] = []
    var boundaryCharacters: [String?] = []
    func layoutDetector(_ detector: LayoutDetector, didDetectWrongLayout result: DetectionResult, boundaryCharacter: String?) {
        results.append(result)
        boundaryCharacters.append(boundaryCharacter)
    }
}

runSuite("LayoutDetector: Detect EN→RU wrong layout") {
    let detector = LayoutDetector()
    let mockDelegate = MockDetectorDelegate()
    detector.delegate = mockDelegate
    detector.currentLayout = .english

    // Type "ghbdtn" (which is "привет" in wrong layout)
    for char in "ghbdtn" {
        detector.addCharacter(String(char))
    }
    detector.flushBuffer()

    assert(mockDelegate.results.count == 1, "should detect one wrong layout")
    if let result = mockDelegate.results.first {
        assertEqual(result.targetLayout, .russian, "target should be Russian")
        assertEqual(result.convertedWord, "привет", "converted should be 'привет'")
    }
}

runSuite("LayoutDetector: Long-word typo suggestions are disabled") {
    let detector = LayoutDetector()
    let mockDelegate = MockDetectorDelegate()
    detector.delegate = mockDelegate
    detector.currentLayout = .english
    for char in "pdhdp" {
        detector.addCharacter(String(char))
    }
    detector.flushBuffer(boundaryCharacter: " ")

    assertEqual(mockDelegate.results.count, 0, "should not run typo-tolerant whole-dictionary lookup")
}

runSuite("LayoutDetector: Avoid aggressive EN→UK typo suggestion") {
    let detector = LayoutDetector()
    let mockDelegate = MockDetectorDelegate()
    detector.delegate = mockDelegate
    detector.currentLayout = .english
    for char in "fethc" {
        detector.addCharacter(String(char))
    }
    detector.flushBuffer(boundaryCharacter: " ")

    assertEqual(mockDelegate.results.count, 0, "should not auto-correct 'fethc' to unrelated Ukrainian word")
}

runSuite("LayoutDetector: Do not suggest for vowel-rich English words") {
    let detector = LayoutDetector()
    let mockDelegate = MockDetectorDelegate()
    detector.delegate = mockDelegate
    detector.currentLayout = .english

    for char in "only" {
        detector.addCharacter(String(char))
    }
    detector.flushBuffer(boundaryCharacter: " ")

    assertEqual(mockDelegate.results.count, 0, "should not auto-correct 'only' to Ukrainian suggestions")
}

runSuite("LayoutDetector: Reject EN→UK bloom false positives") {
    let detector = LayoutDetector()
    let mockDelegate = MockDetectorDelegate()
    detector.delegate = mockDelegate
    detector.currentLayout = .english

    for char in "after" {
        detector.addCharacter(String(char))
    }
    detector.flushBuffer(boundaryCharacter: " ")

    assertEqual(mockDelegate.results.count, 0, "should not convert 'after' to non-exact Ukrainian word")
}

runSuite("LayoutDetector: Convert English 'Ot' to Ukrainian 'Ще' short word") {
    let detector = LayoutDetector()
    let mockDelegate = MockDetectorDelegate()
    detector.delegate = mockDelegate
    detector.currentLayout = .english

    for char in "Ot" {
        detector.addCharacter(String(char))
    }
    detector.flushBuffer(boundaryCharacter: " ")

    assertEqual(mockDelegate.results.count, 1, "should convert short whitelisted Ukrainian word")
    if let result = mockDelegate.results.first {
        assertEqual(result.targetLayout, .ukrainian, "target should be Ukrainian")
        assertEqual(result.convertedWord, "Ще", "should convert to 'Ще'")
    }
}

runSuite("LayoutDetector: Convert Ukrainian 'фаеук' to English 'after'") {
    let detector = LayoutDetector()
    let mockDelegate = MockDetectorDelegate()
    detector.delegate = mockDelegate
    detector.currentLayout = .ukrainian

    for char in "фаеук" {
        detector.addCharacter(String(char))
    }
    detector.flushBuffer(boundaryCharacter: " ")

    assertEqual(mockDelegate.results.count, 1, "should convert wrong-layout Ukrainian buffer to English")
    if let result = mockDelegate.results.first {
        assertEqual(result.targetLayout, .english, "target should be English")
        assertEqual(result.convertedWord, "after", "should convert to 'after'")
    }
}

runSuite("LayoutDetector: Convert English 'gjlsdsvjcm' to Ukrainian 'подивимось'") {
    let detector = LayoutDetector()
    let mockDelegate = MockDetectorDelegate()
    detector.delegate = mockDelegate
    detector.currentLayout = .english
    detector.ukrainianToVariant = .legacy

    for char in "gjlsdsvjcm" {
        detector.addCharacter(String(char))
    }
    detector.flushBuffer(boundaryCharacter: " ")

    assertEqual(mockDelegate.results.count, 1, "should convert to 'подивимось'")
    if let result = mockDelegate.results.first {
        assertEqual(result.targetLayout, .ukrainian, "target should be Ukrainian")
        assertEqual(result.convertedWord, "подивимось", "should convert to 'подивимось'")
    }
}

runSuite("LayoutDetector: Convert Ukrainian 'учзусеув' to English 'expected'") {
    let detector = LayoutDetector()
    let mockDelegate = MockDetectorDelegate()
    detector.delegate = mockDelegate
    detector.currentLayout = .ukrainian

    for char in "учзусеув" {
        detector.addCharacter(String(char))
    }
    detector.flushBuffer(boundaryCharacter: " ")

    assertEqual(mockDelegate.results.count, 1, "should convert to 'expected'")
    if let result = mockDelegate.results.first {
        assertEqual(result.targetLayout, .english, "target should be English")
        assertEqual(result.convertedWord, "expected", "should convert to 'expected'")
    }
}

runSuite("LayoutDetector: Convert Ukrainian 'сщвуч' to English 'codex'") {
    let detector = LayoutDetector()
    let mockDelegate = MockDetectorDelegate()
    detector.delegate = mockDelegate
    detector.currentLayout = .ukrainian

    for char in "сщвуч" {
        detector.addCharacter(String(char))
    }
    detector.flushBuffer(boundaryCharacter: " ")

    assertEqual(mockDelegate.results.count, 1, "should convert to 'codex'")
    if let result = mockDelegate.results.first {
        assertEqual(result.targetLayout, .english, "target should be English")
        assertEqual(result.convertedWord, "codex", "should convert to 'codex'")
    }
}

runSuite("LayoutDetector: Convert Ukrainian 'ершиЖ' to English 'this:'") {
    let detector = LayoutDetector()
    let mockDelegate = MockDetectorDelegate()
    detector.delegate = mockDelegate
    detector.currentLayout = .ukrainian

    for char in "ершиЖ" {
        detector.addCharacter(String(char))
    }
    detector.flushBuffer(boundaryCharacter: " ")

    assertEqual(mockDelegate.results.count, 1, "should convert legacy Ukrainian typed 'this:'")
    if let result = mockDelegate.results.first {
        assertEqual(result.targetLayout, .english, "target should be English")
        assertEqual(result.convertedWord, "this:", "should preserve trailing colon")
    }
}

runSuite("LayoutDetector: Convert Ukrainian 'дуе' to English 'let'") {
    let detector = LayoutDetector()
    let mockDelegate = MockDetectorDelegate()
    detector.delegate = mockDelegate
    detector.currentLayout = .ukrainian

    for char in "дуе" {
        detector.addCharacter(String(char))
    }
    detector.flushBuffer(boundaryCharacter: " ")

    assertEqual(mockDelegate.results.count, 1, "should detect wrong layout for 'дуе'")
    if let result = mockDelegate.results.first {
        assertEqual(result.sourceLayout, .ukrainian, "source should be Ukrainian")
        assertEqual(result.targetLayout, .english, "target should be English")
        assertEqual(result.convertedWord, "let", "should convert 'дуе' to 'let'")
    }
}

runSuite("LayoutDetector: Ukrainian variant fallback converts legacy word to English") {
    let detector = LayoutDetector()
    let mockDelegate = MockDetectorDelegate()
    detector.delegate = mockDelegate
    detector.currentLayout = .ukrainian
    detector.ukrainianFromVariant = .standard
    detector.ukrainianToVariant = .standard

    for char in "Иууьи" {
        detector.addCharacter(String(char))
    }
    detector.flushBuffer(boundaryCharacter: " ")

    assertEqual(mockDelegate.results.count, 1, "should recover from wrong Ukrainian variant assumption")
    if let result = mockDelegate.results.first {
        assertEqual(result.targetLayout, .english, "target should be English")
        assertEqual(result.convertedWord, "Seems", "should convert to 'Seems'")
    }
}

runSuite("LayoutDetector: Convert English ',s' to Ukrainian 'би'") {
    // 1. With ukrainianToVariant = .legacy (direct mapping)
    do {
        let detector = LayoutDetector()
        let mockDelegate = MockDetectorDelegate()
        detector.delegate = mockDelegate
        detector.currentLayout = .english
        detector.ukrainianToVariant = .legacy

        for char in ",s" {
            detector.addCharacter(String(char))
        }
        detector.flushBuffer(boundaryCharacter: " ")

        assertEqual(mockDelegate.results.count, 1, "should detect and convert ',s' to 'би'")
        if let result = mockDelegate.results.first {
            assertEqual(result.targetLayout, .ukrainian, "target should be Ukrainian")
            assertEqual(result.convertedWord, "би", "should convert ',s' to 'би'")
        }
    }

    // 2. With ukrainianToVariant = .standard (fallback mapping)
    do {
        let detector = LayoutDetector()
        let mockDelegate = MockDetectorDelegate()
        detector.delegate = mockDelegate
        detector.currentLayout = .english
        detector.ukrainianToVariant = .standard

        for char in ",s" {
            detector.addCharacter(String(char))
        }
        detector.flushBuffer(boundaryCharacter: " ")

        assertEqual(mockDelegate.results.count, 1, "should detect and convert ',s' to 'би' via variant fallback")
        if let result = mockDelegate.results.first {
            assertEqual(result.targetLayout, .ukrainian, "target should be Ukrainian")
            assertEqual(result.convertedWord, "би", "should convert ',s' to 'би'")
        }
    }
}

runSuite("LayoutDetector: English words with inflections are never converted to Ukrainian") {
    let detector = LayoutDetector()
    let mockDelegate = MockDetectorDelegate()
    detector.delegate = mockDelegate
    detector.currentLayout = .english
    detector.ukrainianToVariant = .legacy

    let testWords = ["keys", "remove", "removes", "removing", "removed", "changes", "wholes", "files", "users", "lines", "checks", "typed"]
    for word in testWords {
        mockDelegate.results.removeAll()
        for char in word {
            detector.addCharacter(String(char))
        }
        detector.flushBuffer(boundaryCharacter: " ")
        assertEqual(mockDelegate.results.count, 0, "'\(word)' in English layout should NOT be corrected or converted")
    }
}

runSuite("LayoutDetector: Acronym fallback preserves case") {
    let detector = LayoutDetector()
    let mockDelegate = MockDetectorDelegate()
    detector.delegate = mockDelegate
    detector.currentLayout = .english

    for char in "CR" {
        detector.addCharacter(String(char))
    }
    detector.flushBuffer()

    assert(mockDelegate.results.count == 1, "should detect acronym fallback")
    if let result = mockDelegate.results.first {
        assertEqual(result.convertedWord, "СК", "should preserve uppercase mapping")
    }
}

runSuite("LayoutDetector: All-caps English token is not auto-corrected") {
    let detector = LayoutDetector()
    let mockDelegate = MockDetectorDelegate()
    detector.delegate = mockDelegate
    detector.currentLayout = .english

    for char in "GDPR" {
        detector.addCharacter(String(char))
    }
    detector.flushBuffer(boundaryCharacter: " ")

    assertEqual(mockDelegate.results.count, 0, "all-caps English acronym should not auto-correct to Cyrillic")
}

runSuite("LayoutDetector: Acronym fallback suppressed in strong current context") {
    let detector = LayoutDetector()
    let mockDelegate = MockDetectorDelegate()
    detector.delegate = mockDelegate
    detector.currentLayout = .english

    func typeWord(_ word: String) {
        for char in word {
            detector.addCharacter(String(char))
        }
        detector.flushBuffer(boundaryCharacter: " ")
    }

    typeWord("another")
    typeWord("issue")
    typeWord("with")
    typeWord("DB")

    assertEqual(mockDelegate.results.count, 0, "acronym should not auto-correct inside strong English context")
}

runSuite("LayoutDetector: Valid word does not trigger") {
    let detector = LayoutDetector()
    let mockDelegate = MockDetectorDelegate()
    detector.delegate = mockDelegate
    detector.currentLayout = .english

    // Type "hello" (valid English word)
    for char in "hello" {
        detector.addCharacter(String(char))
    }
    detector.flushBuffer()

    assertEqual(mockDelegate.results.count, 0, "valid word should not trigger detection")
}

runSuite("LayoutDetector: Ambiguous valid word waits for neighboring layout evidence") {
    let detector = LayoutDetector()
    let mockDelegate = MockDetectorDelegate()
    detector.delegate = mockDelegate
    detector.currentLayout = .ukrainian

    func typeWord(_ word: String) {
        for char in word {
            detector.addCharacter(String(char))
        }
        detector.flushBuffer(boundaryCharacter: " ")
    }

    typeWord("еру")
    assertEqual(mockDelegate.results.count, 0, "valid Ukrainian 'еру' must not be rewritten in isolation")

    typeWord("middle")
    assertEqual(mockDelegate.results.count, 1, "neighboring English evidence should confirm the deferred word")
    if let result = mockDelegate.results.first {
        assertEqual(result.originalWord, "еру middle")
        assertEqual(result.convertedWord, "the middle")
        assertEqual(result.targetLayout, .english)
    }
}

runSuite("LayoutDetector: Mixed scripts ignored") {
    let detector = LayoutDetector()
    let mockDelegate = MockDetectorDelegate()
    detector.delegate = mockDelegate
    detector.currentLayout = .english

    // Mixed Latin+Cyrillic should be ignored
    for char in "heллo" {
        detector.addCharacter(String(char))
    }
    detector.flushBuffer()

    assertEqual(mockDelegate.results.count, 0, "mixed scripts should not trigger detection")
}

runSuite("LayoutDetector: Delete removes from buffer") {
    let detector = LayoutDetector()

    for char in "hello" {
        detector.addCharacter(String(char))
    }
    assertEqual(detector.currentBuffer, "hello")
    detector.deleteLastCharacter()
    assertEqual(detector.currentBuffer, "hell")
    detector.deleteLastCharacter()
    assertEqual(detector.currentBuffer, "hel")
}

runSuite("LayoutDetector: Reset clears state") {
    let detector = LayoutDetector()
    for char in "hello" {
        detector.addCharacter(String(char))
    }
    detector.reset()
    assertEqual(detector.currentBuffer, "", "buffer should be empty after reset")
}

runSuite("LayoutDetector: Suppress ambiguous short correction in Ukrainian context") {
    let detector = LayoutDetector()
    let mockDelegate = MockDetectorDelegate()
    detector.delegate = mockDelegate
    detector.currentLayout = .ukrainian

    func typeWord(_ word: String) {
        for char in word {
            detector.addCharacter(String(char))
        }
        detector.flushBuffer(boundaryCharacter: " ")
    }

    typeWord("зараз")
    typeWord("ссилка")
    typeWord("на")
    typeWord("мейл")
    typeWord("ше")

    assertEqual(mockDelegate.results.count, 0, "short ambiguous word should not be auto-corrected inside a strong Ukrainian context")
}

runSuite("LayoutDetector: Isolated ambiguous short word can still correct") {
    let detector = LayoutDetector()
    let mockDelegate = MockDetectorDelegate()
    detector.delegate = mockDelegate
    detector.currentLayout = .ukrainian

    for char in "ше" {
        detector.addCharacter(String(char))
    }
    detector.flushBuffer(boundaryCharacter: " ")

    assertEqual(mockDelegate.results.count, 1, "isolated short wrong-layout word should still be corrected")
    if let result = mockDelegate.results.first {
        assertEqual(result.convertedWord, "it", "expected keyboard-layout conversion to English")
    }
}

runSuite("LayoutDetector: Merge suppressed short word when next word confirms layout") {
    let detector = LayoutDetector()
    let mockDelegate = MockDetectorDelegate()
    detector.delegate = mockDelegate
    detector.currentLayout = .ukrainian
    detector.ukrainianFromVariant = .legacy

    func typeWord(_ word: String) {
        for char in word {
            detector.addCharacter(String(char))
        }
        detector.flushBuffer(boundaryCharacter: " ")
    }

    // Build a strong Ukrainian context first, so "ше" is suppressed as ambiguous.
    typeWord("зараз")
    typeWord("на")

    for char in "ше" {
        detector.addCharacter(String(char))
    }
    detector.flushBuffer(boundaryCharacter: " ")
    assertEqual(mockDelegate.results.count, 0, "first ambiguous short word should stay pending")

    for char in "цщкли" {
        detector.addCharacter(String(char))
    }
    detector.flushBuffer(boundaryCharacter: " ")

    assertEqual(mockDelegate.results.count, 1, "detector should emit a single merged correction")
    if let result = mockDelegate.results.first {
        assertEqual(result.originalWord, "ше цщкли", "should delete both words in one correction")
        assertEqual(result.convertedWord, "it works", "should restore intended English phrase")
    }
}

runSuite("LayoutDetector: Convert Ukrainian 'Ш' followed by 'цфте' to English 'I want'") {
    let detector = LayoutDetector()
    let mockDelegate = MockDetectorDelegate()
    detector.delegate = mockDelegate
    detector.currentLayout = .ukrainian

    for char in "Ш" {
        detector.addCharacter(String(char))
    }
    detector.flushBuffer(boundaryCharacter: " ")

    for char in "цфте" {
        detector.addCharacter(String(char))
    }
    detector.flushBuffer(boundaryCharacter: " ")

    assert(mockDelegate.results.count >= 1, "should emit correction for Ш / цфте")
    if mockDelegate.results.count == 1 {
        let result = mockDelegate.results[0]
        assertEqual(result.originalWord, "Ш цфте")
        assertEqual(result.convertedWord, "I want")
    } else if mockDelegate.results.count == 2 {
        assertEqual(mockDelegate.results[0].convertedWord, "I")
        assertEqual(mockDelegate.results[1].convertedWord, "want")
    }
}

runSuite("LayoutDetector: Convert English 'f' followed by 'ns' to Ukrainian 'а ті' (standard)") {
    let detector = LayoutDetector()
    let mockDelegate = MockDetectorDelegate()
    detector.delegate = mockDelegate
    detector.currentLayout = .english
    detector.ukrainianToVariant = .standard

    for char in "f" {
        detector.addCharacter(String(char))
    }
    detector.flushBuffer(boundaryCharacter: " ")

    for char in "ns" {
        detector.addCharacter(String(char))
    }
    detector.flushBuffer(boundaryCharacter: " ")

    assert(mockDelegate.results.count >= 1, "should emit correction for f / ns")
    if let result = mockDelegate.results.first {
        assertEqual(result.originalWord, "f ns")
        assertEqual(result.convertedWord, "а ті")
        assertEqual(result.targetLayout, .ukrainian)
    }
}

runSuite("LayoutDetector: Convert English 'f' followed by 'ns' to Ukrainian 'а ти' (legacy)") {
    let detector = LayoutDetector()
    let mockDelegate = MockDetectorDelegate()
    detector.delegate = mockDelegate
    detector.currentLayout = .english
    detector.ukrainianToVariant = .legacy

    for char in "f" {
        detector.addCharacter(String(char))
    }
    detector.flushBuffer(boundaryCharacter: " ")

    for char in "ns" {
        detector.addCharacter(String(char))
    }
    detector.flushBuffer(boundaryCharacter: " ")

    assert(mockDelegate.results.count >= 1, "should emit correction for f / ns")
    if let result = mockDelegate.results.first {
        assertEqual(result.originalWord, "f ns")
        assertEqual(result.convertedWord, "а ти")
        assertEqual(result.targetLayout, .ukrainian)
    }
}

runSuite("LayoutDetector: Reset drops suppressed cross-context history") {
    let detector = LayoutDetector()
    let mockDelegate = MockDetectorDelegate()
    detector.delegate = mockDelegate
    detector.currentLayout = .ukrainian
    detector.ukrainianFromVariant = .legacy

    func typeWord(_ word: String) {
        for char in word {
            detector.addCharacter(String(char))
        }
        detector.flushBuffer(boundaryCharacter: " ")
    }

    typeWord("зараз")
    typeWord("на")
    typeWord("ше")
    assertEqual(mockDelegate.results.count, 0, "ambiguous short word should be pending before reset")

    detector.reset()
    typeWord("цщкли")

    assertEqual(mockDelegate.results.count, 1, "new context should correct only its own word")
    if let result = mockDelegate.results.first {
        assertEqual(result.originalWord, "цщкли", "reset must not merge text from an earlier context")
        assertEqual(result.convertedWord, "works", "current-context conversion should remain intact")
    }
}

runSuite("LayoutDetector: Standalone ':' is never converted to 'Ж' without context") {
    let detector = LayoutDetector()
    let mockDelegate = MockDetectorDelegate()
    detector.delegate = mockDelegate
    detector.currentLayout = .english

    detector.addCharacter(":")
    detector.flushBuffer(boundaryCharacter: "\n")

    assertEqual(mockDelegate.results.count, 0, "standalone ':' without context must not be converted to 'Ж'")
}

runSuite("LayoutDetector: Standalone ':' in English context is not converted to 'Ж'") {
    let detector = LayoutDetector()
    let mockDelegate = MockDetectorDelegate()
    detector.delegate = mockDelegate
    detector.currentLayout = .english

    func typeWord(_ word: String) {
        for char in word {
            detector.addCharacter(String(char))
        }
        detector.flushBuffer(boundaryCharacter: " ")
    }

    typeWord("The")
    typeWord("goal")
    typeWord("is")

    detector.addCharacter(":")
    detector.flushBuffer(boundaryCharacter: "\n")

    assertEqual(mockDelegate.results.count, 0, "standalone ':' after English words must not be converted to 'Ж'")
}

runSuite("LayoutDetector: Standalone ':' in Ukrainian context can be converted to 'Ж'") {
    let detector = LayoutDetector()
    let mockDelegate = MockDetectorDelegate()
    detector.delegate = mockDelegate
    detector.currentLayout = .english

    // Type "Wt" (wrong layout for "Це" in Ukrainian)
    for char in "Wt" {
        detector.addCharacter(String(char))
    }
    detector.flushBuffer(boundaryCharacter: " ")

    assertEqual(mockDelegate.results.count, 1, "'Wt' should be corrected to 'Це'")

    // Now type ":" in the resulting Ukrainian context
    detector.addCharacter(":")
    detector.flushBuffer(boundaryCharacter: " ")

    assertEqual(mockDelegate.results.count, 2, "standalone ':' in Ukrainian context should be detected")
    if mockDelegate.results.count == 2 {
        assertEqual(mockDelegate.results[1].convertedWord, "Ж", "should convert to 'Ж'")
        assertEqual(mockDelegate.results[1].targetLayout, .ukrainian)
    }
}

runSuite("LayoutDetector: Standalone ';' is not converted to 'ж' without context") {
    let detector = LayoutDetector()
    let mockDelegate = MockDetectorDelegate()
    detector.delegate = mockDelegate
    detector.currentLayout = .english

    detector.addCharacter(";")
    detector.flushBuffer(boundaryCharacter: " ")

    assertEqual(mockDelegate.results.count, 0, "standalone ';' without context must not be converted to 'ж'")
}

runSuite("LayoutDetector: Standalone ',' is not converted to 'б' without context") {
    let detector = LayoutDetector()
    let mockDelegate = MockDetectorDelegate()
    detector.delegate = mockDelegate
    detector.currentLayout = .english

    detector.addCharacter(",")
    detector.flushBuffer(boundaryCharacter: " ")

    assertEqual(mockDelegate.results.count, 0, "standalone ',' without context must not be converted to 'б'")
}

runSuite("LayoutDetector: Do not replace isolated single char '-r' to '-к'") {
    let detector = LayoutDetector()
    let mockDelegate = MockDetectorDelegate()
    detector.delegate = mockDelegate
    detector.currentLayout = .english

    for char in "-r" {
        detector.addCharacter(String(char))
    }
    detector.flushBuffer(boundaryCharacter: " ")

    assertEqual(mockDelegate.results.count, 0, "isolated '-r' without context must not be converted to '-к'")
}

runSuite("LayoutDetector: Do not replace isolated single char 'r' to 'к'") {
    let detector = LayoutDetector()
    let mockDelegate = MockDetectorDelegate()
    detector.delegate = mockDelegate
    detector.currentLayout = .english

    detector.addCharacter("r")
    detector.flushBuffer(boundaryCharacter: " ")

    assertEqual(mockDelegate.results.count, 0, "isolated 'r' without context must not be converted to 'к'")
}

runSuite("LayoutDetector: Do not replace '-r' after English words (chars from -r)") {
    let detector = LayoutDetector()
    let mockDelegate = MockDetectorDelegate()
    detector.delegate = mockDelegate
    detector.currentLayout = .english

    func typeWord(_ word: String) {
        for char in word {
            detector.addCharacter(String(char))
        }
        detector.flushBuffer(boundaryCharacter: " ")
    }

    typeWord("chars")
    typeWord("from")
    typeWord("-r")

    assertEqual(mockDelegate.results.count, 0, "'-r' after English words must not be converted to '-к'")
}

runSuite("LayoutDetector: Convert 'r' followed by Russian word 'dhfx' to 'к врач'") {
    let detector = LayoutDetector()
    let mockDelegate = MockDetectorDelegate()
    detector.delegate = mockDelegate
    detector.currentLayout = .english

    for char in "r" {
        detector.addCharacter(String(char))
    }
    detector.flushBuffer(boundaryCharacter: " ")

    for char in "dhfx" {
        detector.addCharacter(String(char))
    }
    detector.flushBuffer(boundaryCharacter: " ")

    assert(mockDelegate.results.count >= 1, "should emit correction for r / dhfx")
    if let result = mockDelegate.results.first {
        assertEqual(result.originalWord, "r dhfx")
        assertEqual(result.convertedWord, "к врач")
        assertEqual(result.targetLayout, .russian)
    }
}

runSuite("LayoutDetector: Convert 'r' to 'к' when target Russian context exists") {
    let detector = LayoutDetector()
    let mockDelegate = MockDetectorDelegate()
    detector.delegate = mockDelegate
    detector.currentLayout = .english

    // Type "gjitk" (wrong layout for "пошел" in Russian)
    for char in "gjitk" {
        detector.addCharacter(String(char))
    }
    detector.flushBuffer(boundaryCharacter: " ")

    assertEqual(mockDelegate.results.count, 1, "'gjitk' should be corrected to 'пошел'")

    // Now type "r" in the resulting Russian context
    detector.addCharacter("r")
    detector.flushBuffer(boundaryCharacter: " ")

    assertEqual(mockDelegate.results.count, 2, "'r' in Russian context should be detected as 'к'")
    if mockDelegate.results.count == 2 {
        assertEqual(mockDelegate.results[1].convertedWord, "к")
        assertEqual(mockDelegate.results[1].targetLayout, .russian)
    }
}

runSuite("LayoutDetector: Convert English 'futynf' to Ukrainian 'агента'") {
    let detector = LayoutDetector()
    let mockDelegate = MockDetectorDelegate()
    detector.delegate = mockDelegate
    detector.currentLayout = .english
    detector.activeSourceSupportedLayouts = [.english]
    detector.allowedLayouts = [.english, .ukrainian]

    for char in "futynf" {
        detector.addCharacter(String(char))
    }
    let result = detector.flushBuffer(boundaryCharacter: " ")
    assert(result != nil, "should detect 'futynf' as wrong layout")
    assertEqual(result?.targetLayout, .ukrainian)
    assertEqual(result?.convertedWord, "агента")
    assertEqual(result?.originalWord, "futynf")
    assert(result?.shouldSwitchLayout == true, "should switch layout to Ukrainian")
}

runSuite("LayoutDetector: Desynchronized layout-only switch for Ukrainian 'агента' in English layout") {
    let detector = LayoutDetector()
    let mockDelegate = MockDetectorDelegate()
    detector.delegate = mockDelegate
    detector.currentLayout = .english
    detector.activeSourceSupportedLayouts = [.english]
    detector.allowedLayouts = [.english, .ukrainian]

    for char in "агента" {
        detector.addCharacter(String(char))
    }
    let result = detector.flushBuffer(boundaryCharacter: " ")
    assert(result != nil, "should detect desynchronized Ukrainian word 'агента' in English layout")
    assertEqual(result?.sourceLayout, .english)
    assertEqual(result?.targetLayout, .ukrainian)
    assertEqual(result?.convertedWord, "агента")
    assertEqual(result?.originalWord, "агента")
    assert(result?.shouldSwitchLayout == true, "should switch layout to Ukrainian")
}

runSuite("LayoutDetector: English 'vs' is not converted to Ukrainian 'ми'") {
    let detector = LayoutDetector()
    let mockDelegate = MockDetectorDelegate()
    detector.delegate = mockDelegate
    detector.currentLayout = .english
    detector.activeSourceSupportedLayouts = [.english]
    detector.allowedLayouts = [.english, .ukrainian]

    for char in "vs" {
        detector.addCharacter(String(char))
    }
    let result = detector.flushBuffer(boundaryCharacter: " ")
    assertEqual(mockDelegate.results.count, 0, "English 'vs' must not be converted to 'ми'")
    assert(result == nil, "'vs' should be kept as valid English")
}

// =============================================================================
// Custom Keyboard Layout & Hybrid Discovery Tests (Plan 005)
// =============================================================================

runSuite("InputSourceDiscoveryEngine: Tier 1 language metadata") {
    let ukProvider = MockInputSourcePropertyReader(
        id: "custom.keylayout.ukrainian",
        localizedName: "Custom Ukrainian",
        languages: ["uk-UA"]
    )
    let ukDesc = InputSourceDiscoveryEngine.classify(provider: ukProvider)
    assert(ukDesc != nil, "should classify provider with 'uk-UA' language")
    assertEqual(ukDesc?.supportedLayouts, Set([.ukrainian]), "should map to .ukrainian")
    assert(ukDesc?.isCustom == true, "should mark as custom")

    let ruProvider = MockInputSourcePropertyReader(
        id: "custom.keylayout.russian",
        localizedName: "Custom Russian",
        languages: ["ru-RU"]
    )
    let ruDesc = InputSourceDiscoveryEngine.classify(provider: ruProvider)
    assert(ruDesc != nil, "should classify provider with 'ru-RU' language")
    assertEqual(ruDesc?.supportedLayouts, Set([.russian]), "should map to .russian")

    let enProvider = MockInputSourcePropertyReader(
        id: "custom.keylayout.english",
        localizedName: "Custom English",
        languages: ["en-US"]
    )
    let enDesc = InputSourceDiscoveryEngine.classify(provider: enProvider)
    assertEqual(enDesc?.supportedLayouts, Set([.english]), "should map to .english")
}

runSuite("InputSourceDiscoveryEngine: Tier 2 token & name heuristics") {
    let birmanProvider = MockInputSourcePropertyReader(
        id: "org.sil.ukelele.keyboardlayout.ru-ua-birman",
        localizedName: "Russian - Ilya Birman Typography",
        languages: []
    )
    let birmanDesc = InputSourceDiscoveryEngine.classify(provider: birmanProvider)
    assert(birmanDesc != nil, "should classify Birman layout from tokens")
    assertEqual(birmanDesc?.supportedLayouts, Set([.russian, .ukrainian]), "Birman layout should support both Russian and Ukrainian")
    assert(birmanDesc?.isCustom == true, "Birman layout should be marked as custom")

    let colemakProvider = MockInputSourcePropertyReader(
        id: "com.custom.colemak",
        localizedName: "Colemak Mod-DH",
        languages: nil
    )
    let colemakDesc = InputSourceDiscoveryEngine.classify(provider: colemakProvider)
    assertEqual(colemakDesc?.supportedLayouts, Set([.english]), "Colemak should map to .english")

    let dvorakProvider = MockInputSourcePropertyReader(
        id: "org.unknown.keylayout.DvorakSpecial",
        localizedName: "Custom Dvorak",
        languages: nil
    )
    let dvorakDesc = InputSourceDiscoveryEngine.classify(provider: dvorakProvider)
    assertEqual(dvorakDesc?.supportedLayouts, Set([.english]), "Dvorak should map to .english")
}

runSuite("InputSourceDiscoveryEngine: Tier 3 UCKeyTranslate probing") {
    let unshifted: [UInt16: Character] = [
        0: "ф",
        1: "ы",
        12: "й",
        30: "ъ",
        39: "э"
    ]
    let option: [UInt16: Character] = [
        1: "і",
        5: "ґ",
        30: "ї",
        39: "є"
    ]
    let probedBirman = MockInputSourcePropertyReader(
        id: "com.unknown.layout.custom",
        localizedName: "Typographic Layout",
        languages: nil,
        unshiftedKeys: unshifted,
        optionKeys: option
    )
    let probedDesc = InputSourceDiscoveryEngine.classify(provider: probedBirman)
    assert(probedDesc != nil, "should classify layout with Cyrillic unshifted + Ukrainian Option keys")
    assertEqual(probedDesc?.supportedLayouts, Set([.russian, .ukrainian]), "should detect hybrid Russian + Ukrainian from probing")
}

runSuite("InputSourceDiscoveryEngine: Ukrainian variant detection") {
    let standardProvider = MockInputSourcePropertyReader(
        id: "custom.ukrainian.standard",
        localizedName: "Ukrainian Custom",
        languages: ["uk"],
        unshiftedKeys: [1: "і", 11: "и"]
    )
    let standardDesc = InputSourceDiscoveryEngine.classify(provider: standardProvider)
    assertEqual(standardDesc?.ukrainianVariant, .standard, "should detect standard variant")

    let legacyProvider = MockInputSourcePropertyReader(
        id: "custom.ukrainian.legacy",
        localizedName: "Ukrainian Legacy Custom",
        languages: ["uk"],
        unshiftedKeys: [1: "и", 11: "і"]
    )
    let legacyDesc = InputSourceDiscoveryEngine.classify(provider: legacyProvider)
    assertEqual(legacyDesc?.ukrainianVariant, .legacy, "should detect legacy variant")
}

runSuite("Hybrid Layout: Multi-language validation without correction (No Death Spiral)") {
    let detector = LayoutDetector()
    detector.activeSourceSupportedLayouts = [.russian, .ukrainian]
    detector.currentLayout = .russian
    detector.currentInputSourceID = "org.sil.ukelele.keyboardlayout.ru-ua-birman"
    detector.preferredSourceIDProvider = { layout in
        layout == .english ? "com.apple.keylayout.ABC" : "org.sil.ukelele.keyboardlayout.ru-ua-birman"
    }

    let ukrainianWords = ["привіт", "єдина", "справи", "сьогодні", "перевірка"]
    for word in ukrainianWords {
        for char in word {
            detector.addCharacter(String(char))
        }
        let result = detector.flushBuffer(boundaryCharacter: " ")
        assert(result == nil, "Ukrainian word '\(word)' on hybrid Birman layout must NOT be corrected or flickered")
    }

    let russianWords = ["привет", "хорошо", "погода", "сегодня", "проверка"]
    for word in russianWords {
        for char in word {
            detector.addCharacter(String(char))
        }
        let result = detector.flushBuffer(boundaryCharacter: " ")
        assert(result == nil, "Russian word '\(word)' on hybrid Birman layout must NOT be corrected")
    }
}

runSuite("Hybrid Layout: Mistype on Birman switches to ABC") {
    let detector = LayoutDetector()
    detector.activeSourceSupportedLayouts = [.russian, .ukrainian]
    detector.currentLayout = .russian
    detector.currentInputSourceID = "org.sil.ukelele.keyboardlayout.ru-ua-birman"
    detector.preferredSourceIDProvider = { layout in
        layout == .english ? "com.apple.keylayout.ABC" : "org.sil.ukelele.keyboardlayout.ru-ua-birman"
    }

    for char in "руддщ" {
        detector.addCharacter(String(char))
    }
    let result = detector.flushBuffer(boundaryCharacter: " ")
    assert(result != nil, "'руддщ' should be detected as wrong layout")
    assertEqual(result?.targetLayout, .english)
    assertEqual(result?.convertedWord, "hello")
    assert(result?.shouldSwitchLayout == true, "should switch to English")
}

runSuite("Hybrid Layout: Different layout on shared source still corrects") {
    let detector = LayoutDetector()
    let mockDelegate = MockDetectorDelegate()
    detector.delegate = mockDelegate
    detector.activeSourceSupportedLayouts = [.english, .ukrainian]
    detector.currentLayout = .english
    detector.currentInputSourceID = "test.hybrid"
    detector.allowedLayouts = [.ukrainian]
    detector.preferredSourceIDProvider = { _ in "test.hybrid" }

    for char in "ghbdsn" {
        detector.addCharacter(String(char))
    }
    detector.flushBuffer(boundaryCharacter: " ")

    assertEqual(mockDelegate.results.count, 1, "shared physical source must not suppress a different logical layout")
    assertEqual(mockDelegate.results.first?.targetLayout, .ukrainian)
    assertEqual(mockDelegate.results.first?.convertedWord, "привіт")
}

runSuite("Hybrid Layout: Self-switch suppression") {
    let detector = LayoutDetector()
    detector.activeSourceSupportedLayouts = [.russian, .ukrainian]
    detector.currentLayout = .russian
    detector.currentInputSourceID = "org.sil.ukelele.keyboardlayout.ru-ua-birman"
    detector.preferredSourceIDProvider = { _ in
        "org.sil.ukelele.keyboardlayout.ru-ua-birman"
    }

    assertEqual(detector.currentInputSourceID, detector.preferredSourceIDProvider?(.ukrainian))
}

runSuite("InputSourceDiscoveryEngine: Apple native Ukrainian layout ignores Option probing for Russian") {
    let appleUkProvider = MockInputSourcePropertyReader(
        id: "com.apple.keylayout.Ukrainian",
        localizedName: "Ukrainian",
        languages: ["uk"],
        unshiftedKeys: [0: "ф", 1: "і", 11: "и", 12: "й", 30: "ї", 39: "є"],
        optionKeys: [1: "ы", 5: "ґ", 30: "ъ", 39: "э"]
    )
    let desc = InputSourceDiscoveryEngine.classify(provider: appleUkProvider)
    assert(desc != nil, "should classify Apple Ukrainian layout")
    assertEqual(desc?.supportedLayouts, Set([.ukrainian]), "native Ukrainian must not claim Russian layout via Option probing")
    assertEqual(desc?.isCustom, false, "Apple native layout is not custom")
}

runSuite("InputSourceDiscoveryEngine: Apple native layout is classified by its primary language only") {
    // What macOS reports for "Ukrainian – Legacy": every language its script can write.
    let appleUkProvider = MockInputSourcePropertyReader(
        id: "com.apple.keylayout.Ukrainian",
        localizedName: "Ukrainian – Legacy",
        languages: ["uk", "be", "bg", "bs_Cyrl", "mk", "myv", "ru", "sr", "sr_Cyrl"],
        unshiftedKeys: [0: "ф", 1: "и", 11: "і", 12: "й", 30: "ї", 39: "є"]
    )
    let appleDesc = InputSourceDiscoveryEngine.classify(provider: appleUkProvider)
    assertEqual(appleDesc?.supportedLayouts, Set([.ukrainian]), "'ru' further down Apple's list must not make the Ukrainian layout a Russian one")
    assertEqual(appleDesc?.ukrainianVariant, .legacy, "legacy variant is still detected")

    let customProvider = MockInputSourcePropertyReader(
        id: "org.example.keylayout.cyrillic-duo",
        localizedName: "Cyrillic Duo",
        languages: ["uk", "ru"]
    )
    let customDesc = InputSourceDiscoveryEngine.classify(provider: customProvider)
    assertEqual(customDesc?.supportedLayouts, Set([.ukrainian, .russian]), "third-party layouts keep every language they declare")
}

runSuite("WordValidator: 'VNC' and 'vnc' are recognized as valid English words via allow override") {
    assert(WordValidator.shared.validate("vnc", language: .english).isValid, "'vnc' should be valid English")
    assert(WordValidator.shared.validate("VNC", language: .english).isValid, "'VNC' should be valid English")
}

runSuite("WordValidator: 'блін' is recognized as a valid Ukrainian word via allow override") {
    let result = WordValidator.shared.validate("блін", language: .ukrainian)
    assert(result.isValid, "'блін' should be a valid word in Ukrainian")
}

func flushWord(_ detector: LayoutDetector, _ word: String) -> DetectionResult? {
    detector.discardBuffer()
    for char in word {
        detector.addCharacter(String(char))
    }
    return detector.flushBuffer(boundaryCharacter: " ")
}

runSuite("LayoutDetector: Cyrillic source is never converted to another Cyrillic layout") {
    let detector = LayoutDetector()
    detector.currentLayout = .ukrainian
    detector.ukrainianFromVariant = .legacy
    detector.allowedLayouts = [.english, .ukrainian, .russian]
    assert(flushWord(detector, "блін") == nil, "'блін' must not be converted to Russian 'блин'")
    assert(flushWord(detector, "єто") == nil, "'єто' must not be converted to Russian 'это'")
    detector.currentLayout = .russian
    assert(flushWord(detector, "вы") == nil || flushWord(detector, "вы")?.targetLayout == .english,
           "Russian text must never become Ukrainian")
}

runSuite("LayoutMapper: Ukrainian <-> Russian conversion is the identity") {
    assertEqual(LayoutMapper.convert("єто", from: .ukrainian, to: .russian), "єто", "UK→RU must not convert")
    assertEqual(LayoutMapper.convert("вы", from: .russian, to: .ukrainian), "вы", "RU→UK must not convert")
    let targets = LayoutMapper.convertToAlternatives("вы", from: .russian).map { $0.0 }
    assertEqual(targets, [.english], "a Cyrillic source may only convert to English")
}

runSuite("LayoutDetector: Latin typed under Ukrainian layout is never replaced by Russian") {
    let detector = LayoutDetector()
    detector.currentLayout = .ukrainian
    detector.currentInputSourceID = "com.apple.keylayout.Ukrainian"
    detector.activeSourceSupportedLayouts = [.ukrainian]
    detector.allowedLayouts = [.english, .ukrainian, .russian]
    detector.preferredSourceIDProvider = { layout in layout == .ukrainian ? "com.apple.keylayout.Ukrainian" : nil }
    detector.preferredCyrillicLayout = .ukrainian
    assert(flushWord(detector, "ds") == nil, "'ds' under Ukrainian must not become Russian 'вы'")
    detector.preferredCyrillicLayout = nil
    assert(flushWord(detector, "ds") == nil, "'ds' under Ukrainian must not become Russian even without history")
}

runSuite("LayoutDetector: Latin text converts only to the last-used Cyrillic layout") {
    let detector = LayoutDetector()
    detector.currentLayout = .english
    detector.currentInputSourceID = "com.apple.keylayout.ABC"
    detector.activeSourceSupportedLayouts = [.english]
    detector.allowedLayouts = [.english, .ukrainian, .russian]
    detector.preferredSourceIDProvider = { _ in nil }

    detector.preferredCyrillicLayout = .ukrainian
    let ua = flushWord(detector, "ghbdsn")
    assertEqual(ua?.targetLayout, .ukrainian, "Latin 'ghbdsn' should convert to Ukrainian when UA was last used")
    assertEqual(ua?.convertedWord, "привіт", "converted word should be Ukrainian 'привіт'")

    detector.preferredCyrillicLayout = .russian
    let ru = flushWord(detector, "ghbdtn")
    assertEqual(ru?.targetLayout, .russian, "Latin 'ghbdtn' should convert to Russian when RU was last used")
    assertEqual(ru?.convertedWord, "привет", "converted word should be Russian 'привет'")

    detector.preferredCyrillicLayout = .ukrainian
    assert(flushWord(detector, "ds")?.targetLayout != .russian, "'ds' must not become Russian 'вы' when UA was last used")
}

// =============================================================================
// Run-level context: words typed back-to-back share one layout
// =============================================================================

runSuite("LayoutDetector: Ambiguous word outlives a short neighbour until the run resolves") {
    let detector = LayoutDetector()
    detector.currentLayout = .ukrainian

    assert(flushWord(detector, "філ") == nil, "valid Ukrainian 'філ' must not be rewritten in isolation")
    let me = flushWord(detector, "ьу")
    assertEqual(me?.originalWord, "ьу", "a lone two-letter word is too weak to drag the ambiguous word along")
    assertEqual(me?.convertedWord, "me")

    let more = flushWord(detector, "ьщку")
    assertEqual(more?.originalWord, "філ me ьщку", "the confirming word must reach back over everything on screen since the run began")
    assertEqual(more?.convertedWord, "ask me more")
    assertEqual(more?.targetLayout, .english)
    assert(more?.shouldSwitchLayout == true, "a resolved run switches the layout")
}

runSuite("LayoutDetector: Ambiguous words of any length are reachable") {
    let detector = LayoutDetector()
    detector.currentLayout = .ukrainian

    assert(flushWord(detector, "туче") == nil, "valid Ukrainian 'туче' must not be rewritten in isolation")
    let more = flushWord(detector, "ьщку")
    assertEqual(more?.originalWord, "туче ьщку")
    assertEqual(more?.convertedWord, "next more")
}

runSuite("LayoutDetector: Words already corrected are not retyped") {
    let detector = LayoutDetector()
    detector.currentLayout = .ukrainian
    detector.ukrainianFromVariant = .legacy

    assertEqual(flushWord(detector, "фил")?.convertedWord, "ask", "'фил' is not Ukrainian, so it converts on its own")
    let me = flushWord(detector, "ьу")
    assertEqual(me?.originalWord, "ьу", "the second word must not delete and retype the first")
    assert(me?.shouldSwitchLayout == true, "two agreeing short words switch the layout")

    let mixed = LayoutDetector()
    mixed.currentLayout = .ukrainian
    mixed.ukrainianFromVariant = .legacy
    assertEqual(flushWord(mixed, "фил")?.convertedWord, "ask")
    assert(flushWord(mixed, "еру") == nil, "'еру' stands as typed")
    let more = flushWord(mixed, "ьщку")
    assertEqual(more?.originalWord, "еру ьщку", "the sweep starts at the first word that changes, not at one already corrected")
    assertEqual(more?.convertedWord, "the more")
}

runSuite("LayoutDetector: Ambiguous word sides with the Ukrainian text before it") {
    let detector = LayoutDetector()
    detector.currentLayout = .ukrainian
    detector.ukrainianFromVariant = .legacy

    assert(flushWord(detector, "лист") == nil, "'лист' is plain Ukrainian")
    assert(flushWord(detector, "від") == nil, "'від' also reads as English 'dbl', but stands as typed")
    let google = flushWord(detector, "пщщпду")
    assertEqual(google?.originalWord, "пщщпду", "'від' follows a word that only makes sense in Ukrainian and must stay")
    assertEqual(google?.convertedWord, "google")
}

runSuite("LayoutDetector: Ambiguous word sides with the English text before it") {
    let detector = LayoutDetector()
    detector.currentLayout = .english

    assert(flushWord(detector, "check") == nil, "'check' is plain English")
    assert(flushWord(detector, "the") == nil, "'the' also reads as Ukrainian 'еру', but stands as typed")
    let hello = flushWord(detector, "ghbdsn")
    assertEqual(hello?.originalWord, "ghbdsn", "'the' follows a word that only makes sense in English and must stay")
    assertEqual(hello?.convertedWord, "привіт")
}

runSuite("LayoutDetector: Run sweep stops at Enter and at words it cannot place") {
    do {
        let detector = LayoutDetector()
        detector.currentLayout = .ukrainian
        detector.addCharacter("еру")
        assert(detector.flushBuffer(boundaryCharacter: "\n") == nil, "'еру' stands as typed")
        let middle = flushWord(detector, "ьшввду")
        assertEqual(middle?.originalWord, "ьшввду", "text before Enter may already be submitted and must not be rewritten")
        assertEqual(middle?.convertedWord, "middle")
    }
    do {
        let detector = LayoutDetector()
        detector.currentLayout = .ukrainian
        assert(flushWord(detector, "еру") == nil, "'еру' stands as typed")
        assert(flushWord(detector, "щщщщ") == nil, "'щщщщ' is a word in neither layout")
        let middle = flushWord(detector, "ьшввду")
        assertEqual(middle?.originalWord, "ьшввду", "the sweep must not jump over a word it cannot convert")
    }
}

// The same rules through the real InputEngine, where the delete count decides what the app loses.

final class CorrectionPlanLog: @unchecked Sendable {
    private let lock = NSLock()
    private var plans: [CorrectionPlan] = []
    func add(_ plan: CorrectionPlan) { lock.lock(); plans.append(plan); lock.unlock() }
    func all() -> [CorrectionPlan] { lock.lock(); defer { lock.unlock() }; return plans }
}

enum TypedKey {
    case text(String)
    case space
    case backspace
}

final class DetectionObserver: LayoutDetectorDelegate {
    let onDetection: () -> Void
    init(_ onDetection: @escaping () -> Void) { self.onDetection = onDetection }
    func layoutDetector(_ detector: LayoutDetector, didDetectWrongLayout result: DetectionResult, boundaryCharacter: String?) {
        onDetection()
    }
}

func typeOnUkrainianLayout(_ keys: [TypedKey], variant: UkrainianKeyboardVariant, failEmissionAt: Int = 0, rejectFirstDetection: Bool = false) -> [CorrectionPlan] {
    let context = InputContextSnapshot(
        epoch: 1,
        frontmostPID: 100,
        appAllowed: true,
        layout: .ukrainian,
        inputSourceID: "com.apple.keylayout.Ukrainian",
        secureFocus: .notSecure
    )
    let store = CaptureStateStore(context: context, hotkeys: HotkeyConfiguration(hotkeyModifiers: 0))
    let log = CorrectionPlanLog()
    let detector = LayoutDetector()
    var didReject = false
    detector.preferredSourceIDProvider = { _ in nil }
    let observer = DetectionObserver {
        if rejectFirstDetection && !didReject {
            didReject = true
            // A newer physical event makes the pending request ineligible without
            // changing the run retained by the input state machine.
            _ = store.capture(timestamp: 0, kind: .character(""), keyCode: 0,
                              flagsRawValue: 0, isAutorepeat: false, sourcePID: 1, sourceUserData: 0)
        }
    }
    detector.delegate = observer
    let engine = InputEngine(
        captureState: store,
        initialContext: context,
        preferences: InputPreferencesSnapshot(isEnabled: true, correctionMode: .automatic),
        detector: detector,
        correctionEmission: { plan in
            log.add(plan)
            return log.all().count != failEmissionAt
        }
    )
    engine.updateDetectionConfiguration(
        allowedLayouts: [.english, .ukrainian],
        preferredCyrillicLayout: .ukrainian,
        activeSourceSupportedLayouts: [.ukrainian],
        ukrainianFromVariant: variant,
        ukrainianToVariant: variant
    )
    func send(_ kind: CapturedInput.Kind) {
        engine.enqueue(store.capture(
            timestamp: 0,
            kind: kind,
            keyCode: 0,
            flagsRawValue: 0,
            isAutorepeat: false,
            sourcePID: 1,
            sourceUserData: 0
        ))
    }
    // Detection and emission hop queues, and a correction is dropped if the next key beats it.
    func settle() {
        let drained = DispatchSemaphore(value: 0)
        engine.drainPipeline { drained.signal() }
        drained.wait()
    }
    for key in keys {
        switch key {
        case .text(let text):
            for character in text { send(.character(String(character))) }
        case .space:
            send(.boundary(" "))
            settle()
        case .backspace:
            send(.delete)
        }
    }
    withExtendedLifetime(observer) {}
    return log.all()
}

runSuite("InputEngine: First word typed after backspacing is corrected once the run resolves") {
    let plans = typeOnUkrainianLayout(
        [.backspace, .backspace, .text("фил"), .space, .text("ьу"), .space, .text("йгуиешщти"), .space],
        variant: .legacy
    )
    assertEqual(plans.count, 2, "'ask' may be a fragment and must wait; 'me' and 'questions' each trigger a correction")
    assertEqual(plans.first?.originalText, "ьу")
    assertEqual(plans.last?.originalText, "фил me йгуиешщти")
    assertEqual(plans.last?.correctedText, "ask me questions")
    assertEqual(plans.last?.deleteCount, 17, "three words, two spaces between them and the trailing space")
    assertEqual(plans.last?.targetLayout, .english)
}

runSuite("InputEngine: Run sweep deletes exactly what is on screen") {
    let plans = typeOnUkrainianLayout(
        [.text("філ"), .space, .text("ьу"), .space, .text("ьщку"), .space],
        variant: .standard
    )
    assertEqual(plans.last?.correctedText, "ask me more")
    assertEqual(plans.last?.replacementText, "ask me more ")
    assertEqual(plans.last?.deleteCount, 12)
}

runSuite("InputEngine: Failed or rejected corrections leave observed run text intact") {
    let keys: [TypedKey] = [.text("філ"), .space, .text("ьу"), .space, .text("ьщку"), .space]
    for reject in [false, true] {
        let plans = typeOnUkrainianLayout(keys, variant: .standard,
                                        failEmissionAt: reject ? 0 : 1, rejectFirstDetection: reject)
        assertEqual(plans.count, reject ? 1 : 2, "exercise the intended cancellation/emission path")
        assertEqual(plans.last?.originalText, "філ ьу ьщку", "undo must retain the actual, uncorrected screen text")
        assertEqual(plans.last?.correctedText, "ask me more")
        assertEqual(plans.last?.replacementText, "ask me more ")
        assertEqual(plans.last?.deleteCount, 12)
    }
}

runSuite("InputEngine: Failed sweep preserves earlier confirmed conversions only") {
    let plans = typeOnUkrainianLayout(
        [.text("філ"), .space, .text("ьу"), .space, .text("ьщку"), .space, .text("йгуиешщти"), .space],
        variant: .standard, failEmissionAt: 2
    )
    assertEqual(plans.count, 3)
    assertEqual(plans.last?.originalText, "філ me ьщку йгуиешщти", "failed sweep must not mark earlier words converted; confirmed 'me' stays converted")
    assertEqual(plans.last?.correctedText, "ask me more questions")
    assertEqual(plans.last?.replacementText, "ask me more questions ")
    assertEqual(plans.last?.deleteCount, 22)
}

runSuite("InputEngine: Backspacing into a deferred word never deletes the text before it") {
    // Screen after the last space: "еруь " — five characters.
    let plans = typeOnUkrainianLayout(
        [.text("еру"), .space, .backspace, .text("ь"), .space],
        variant: .standard
    )
    assertEqual(plans.count, 1)
    assertEqual(plans.first?.originalText, "еруь", "the reopened word must not also be counted as an earlier word")
    assertEqual(plans.first?.correctedText, "them")
    assertEqual(plans.first?.deleteCount, 5)
}

runSuite("InputEngine: A second space ends the run") {
    // Screen after the last space: "еру  ьшввду " — the journal holds no token for the extra space.
    let plans = typeOnUkrainianLayout(
        [.text("еру"), .space, .space, .text("ьшввду"), .space],
        variant: .standard
    )
    assertEqual(plans.count, 1)
    assertEqual(plans.first?.originalText, "ьшввду", "a span that skips a character would delete one too few")
    assertEqual(plans.first?.deleteCount, 7)
}

// =============================================================================
// Synthetic Coverage Tests (EN ↔︎ UK)
// =============================================================================

runSuite("Synthetic: UK → EN coverage") {
    let filterCurrent = DictionaryLoader.shared.bloomFilter(for: .english)
    let filterTarget = DictionaryLoader.shared.bloomFilter(for: .ukrainian)
    var total = 0
    var convertible = 0
    var ambiguous = 0
    var invalidTarget = 0

    forEachDictionaryWord(language: .ukrainian) { word in
        total += 1
        let gibberish = LayoutMapper.convert(word, from: .ukrainian, to: .english)
        let currentValid = filterCurrent.mightContain(gibberish)
        let targetValid = filterTarget.mightContain(word)
        if !targetValid {
            invalidTarget += 1
            return
        }
        if currentValid {
            ambiguous += 1
        } else {
            convertible += 1
        }
    }

    let convertibleRate = total > 0 ? Double(convertible) / Double(total) : 0
    let ambiguousRate = total > 0 ? Double(ambiguous) / Double(total) : 0
    print("  total: \(total), convertible: \(convertible) (\(String(format: "%.2f", convertibleRate * 100))%)")
    print("  ambiguous: \(ambiguous) (\(String(format: "%.2f", ambiguousRate * 100))%), invalid target: \(invalidTarget)")
    assert(total > 0, "ukrainian dictionary should not be empty")
}

runSuite("Synthetic: EN → UK coverage") {
    let filterCurrent = DictionaryLoader.shared.bloomFilter(for: .ukrainian)
    let filterTarget = DictionaryLoader.shared.bloomFilter(for: .english)
    var total = 0
    var convertible = 0
    var ambiguous = 0
    var invalidTarget = 0

    forEachDictionaryWord(language: .english) { word in
        total += 1
        let gibberish = LayoutMapper.convert(word, from: .english, to: .ukrainian)
        let currentValid = filterCurrent.mightContain(gibberish)
        let targetValid = filterTarget.mightContain(word)
        if !targetValid {
            invalidTarget += 1
            return
        }
        if currentValid {
            ambiguous += 1
        } else {
            convertible += 1
        }
    }

    let convertibleRate = total > 0 ? Double(convertible) / Double(total) : 0
    let ambiguousRate = total > 0 ? Double(ambiguous) / Double(total) : 0
    print("  total: \(total), convertible: \(convertible) (\(String(format: "%.2f", convertibleRate * 100))%)")
    print("  ambiguous: \(ambiguous) (\(String(format: "%.2f", ambiguousRate * 100))%), invalid target: \(invalidTarget)")
    assert(total > 0, "english dictionary should not be empty")
}

// =============================================================================
// Personal Exceptions (Plan 02 Slice 1)
// =============================================================================

runSuite("PersonalExceptions: Normalization & Canonicalization") {
    // Case variants
    assertEqual(PersonalExceptionsPolicy.canonicalize("Apple"), "apple", "lowercase Apple")
    assertEqual(PersonalExceptionsPolicy.canonicalize("APPLE"), "apple", "lowercase APPLE")
    assertEqual(PersonalExceptionsPolicy.canonicalize("КиЇв"), "київ", "lowercase Ukrainian letters")

    // NFC / NFD canonical composition
    let decomposed = "e\u{0301}"
    let precomposed = "é"
    assertEqual(PersonalExceptionsPolicy.canonicalize(decomposed), precomposed, "NFD must compose to NFC")
    assertEqual(PersonalExceptionsPolicy.canonicalize(precomposed), precomposed, "NFC must stay NFC")

    // All three apostrophes: ASCII, U+2019, U+02BC
    assertEqual(PersonalExceptionsPolicy.canonicalize("don't"), "don't", "ASCII apostrophe")
    assertEqual(PersonalExceptionsPolicy.canonicalize("don’t"), "don't", "U+2019 curly apostrophe")
    assertEqual(PersonalExceptionsPolicy.canonicalize("сімʼя"), "сім'я", "U+02BC modifier letter apostrophe")
    assertEqual(PersonalExceptionsPolicy.canonicalize("м’ясо"), "м'ясо", "Ukrainian curly apostrophe")
    assertEqual(PersonalExceptionsPolicy.canonicalize("мʼясо"), "м'ясо", "Ukrainian modifier letter apostrophe")

    // Diacritics preserved (no accent stripping)
    assertEqual(PersonalExceptionsPolicy.canonicalize("café"), "café", "diacritics must not be stripped")
    assert(PersonalExceptionsPolicy.canonicalize("café") != "cafe", "café is distinct from cafe")

    // Hyphens and backticks remain distinct
    assertEqual(PersonalExceptionsPolicy.canonicalize("foo-bar"), "foo-bar", "hyphen preserved")
    assertEqual(PersonalExceptionsPolicy.canonicalize("foo`bar"), "foo`bar", "backtick preserved")
    assert(PersonalExceptionsPolicy.canonicalize("foo-bar") != PersonalExceptionsPolicy.canonicalize("foo`bar"), "hyphen and backtick are distinct")
    assert(PersonalExceptionsPolicy.canonicalize("foo'bar") != PersonalExceptionsPolicy.canonicalize("foo-bar"), "apostrophe and hyphen are distinct")
}

runSuite("PersonalExceptions: Validation rules & boundaries") {
    // Valid words
    check(PersonalExceptionsPolicy.validate(candidate: "apple") == .success("apple"), "valid word apple")
    check(PersonalExceptionsPolicy.validate(candidate: "don't") == .success("don't"), "valid word don't")
    check(PersonalExceptionsPolicy.validate(candidate: "v2") == .success("v2"), "valid word v2")
    check(PersonalExceptionsPolicy.validate(candidate: "сім'я") == .success("сім'я"), "valid word сім'я")
    check(PersonalExceptionsPolicy.validate(candidate: "foo-bar") == .success("foo-bar"), "valid word foo-bar")
    check(PersonalExceptionsPolicy.validate(candidate: "foo`bar") == .success("foo`bar"), "valid word foo`bar")
    check(PersonalExceptionsPolicy.validate(candidate: "  swift  ") == .success("swift"), "whitespace trimmed before validation")

    // Empty
    check(PersonalExceptionsPolicy.validate(candidate: "") == .failure(.empty), "empty rejected")
    check(PersonalExceptionsPolicy.validate(candidate: "   ") == .failure(.empty), "whitespace-only rejected")

    // Length ceilings: 64 Characters, 256 bytes
    let word64 = String(repeating: "a", count: 64)
    check(PersonalExceptionsPolicy.validate(candidate: word64) == .success(word64), "64 chars accepted")
    let word65 = String(repeating: "a", count: 65)
    check(PersonalExceptionsPolicy.validate(candidate: word65) == .failure(.tooLong(65)), "65 chars rejected")

    // No letters
    check(PersonalExceptionsPolicy.validate(candidate: "12345") == .failure(.noLetters), "pure digits rejected")
    check(PersonalExceptionsPolicy.validate(candidate: "-") == .failure(.noLetters), "pure punctuation rejected")

    // Invalid characters
    check(PersonalExceptionsPolicy.validate(candidate: "foo bar") == .failure(.invalidCharacter(" ")), "space rejected")
    check(PersonalExceptionsPolicy.validate(candidate: "foo\nbar") == .failure(.invalidCharacter("\n")), "newline rejected")
    check(PersonalExceptionsPolicy.validate(candidate: "foo🎉") == .failure(.invalidCharacter("🎉")), "emoji rejected")
    check(PersonalExceptionsPolicy.validate(candidate: "https://apple.com") == .failure(.invalidCharacter(":")), "url rejected")
    check(PersonalExceptionsPolicy.validate(candidate: "/usr/bin") == .failure(.invalidCharacter("/")), "path rejected")
    check(PersonalExceptionsPolicy.validate(candidate: "user@domain") == .failure(.invalidCharacter("@")), "@ rejected")

    // Punctuation positioning
    check(PersonalExceptionsPolicy.validate(candidate: "-foo") == .failure(.invalidPunctuationPosition), "leading hyphen rejected")
    check(PersonalExceptionsPolicy.validate(candidate: "'foo") == .failure(.invalidPunctuationPosition), "leading apostrophe rejected")
    check(PersonalExceptionsPolicy.validate(candidate: "foo-") == .failure(.invalidPunctuationPosition), "trailing hyphen rejected")
    check(PersonalExceptionsPolicy.validate(candidate: "\u{0301}foo") == .failure(.invalidCharacter("\u{0301}")), "leading combining mark rejected")
    check(PersonalExceptionsPolicy.validate(candidate: "foo'") == .failure(.invalidPunctuationPosition), "trailing apostrophe rejected")
    check(PersonalExceptionsPolicy.validate(candidate: "foo--bar") == .failure(.invalidPunctuationPosition), "adjacent hyphens rejected")
    check(PersonalExceptionsPolicy.validate(candidate: "foo''bar") == .failure(.invalidPunctuationPosition), "adjacent apostrophes rejected")
}

runSuite("PersonalExceptions: Key derivation & matching") {
    // Key derivation from tokens
    assertEqual(PersonalExceptionsPolicy.deriveMatchingKey(from: "foo"), "foo", "derive plain foo")
    assertEqual(PersonalExceptionsPolicy.deriveMatchingKey(from: "foo,"), "foo", "derive foo,")
    assertEqual(PersonalExceptionsPolicy.deriveMatchingKey(from: "foo."), "foo", "derive foo.")
    assertEqual(PersonalExceptionsPolicy.deriveMatchingKey(from: "\"foo"), "foo", "derive \"foo")
    assertEqual(PersonalExceptionsPolicy.deriveMatchingKey(from: "foo!?"), "foo", "derive foo!?")
    assertEqual(PersonalExceptionsPolicy.deriveMatchingKey(from: "don't"), "don't", "derive don't with internal apostrophe")
    assertEqual(PersonalExceptionsPolicy.deriveMatchingKey(from: "don’t"), "don't", "derive don’t with curly apostrophe")
    assertEqual(PersonalExceptionsPolicy.deriveMatchingKey(from: "сімʼя"), "сім'я", "derive сімʼя with U+02BC")
    assertEqual(PersonalExceptionsPolicy.deriveMatchingKey(from: "kj,"), "kj", "derive kj, -> kj (documented collision)")

    // Matching policy
    let policy = PersonalExceptionsPolicy(words: ["foo", "don't", "сім'я", "cafe"])
    check(policy.matches(rawToken: "foo"), "exact match foo")
    check(policy.matches(rawToken: "Foo"), "case variant Foo matches")
    check(policy.matches(rawToken: "FOO"), "all-caps FOO matches")
    check(policy.matches(rawToken: "foo,"), "token with comma foo, matches")
    check(policy.matches(rawToken: "foo."), "token with period foo. matches")
    check(policy.matches(rawToken: "\"foo"), "token with leading quote \"foo matches")
    check(policy.matches(rawToken: "don't"), "don't matches")
    check(policy.matches(rawToken: "don’t"), "don’t with curly apostrophe matches")
    check(policy.matches(rawToken: "сімʼя"), "сімʼя with modifier apostrophe matches")

    // Non-matches (no substring, no prefix, distinct tokens)
    check(!policy.matches(rawToken: "foobar"), "prefix foobar must not match foo")
    check(!policy.matches(rawToken: "foo-bar"), "hyphenated foo-bar must not match foo")
    check(!policy.matches(rawToken: "bar"), "unrelated word must not match")
    check(!policy.matches(rawToken: "café"), "café must not match cafe (accents distinct)")
}

runSuite("PersonalExceptions: Store persistence & isolation") {
    autoreleasepool {
        let suiteName = "com.switchfix.tests.personal-exceptions.\(UUID().uuidString)"
        let isolatedDefaults = UserDefaults(suiteName: suiteName)!
        defer {
            isolatedDefaults.removePersistentDomain(forName: suiteName)
        }

        let store = PersonalExceptionsStore(defaults: isolatedDefaults)

        // Empty startup
        let initialPolicy = store.loadPolicy()
        check(initialPolicy.isEmpty, "initial store must be empty")
        check(initialPolicy.count == 0, "initial count is 0")

        // Add words
        let add1 = store.add(candidate: "Apple")
        check(add1 == .success(PersonalExceptionsPolicy(words: ["apple"]), addedWord: "apple"), "add Apple succeeds as canonical apple")
        let add2 = store.add(candidate: "don’t")
        check(add2 == .success(PersonalExceptionsPolicy(words: ["apple", "don't"]), addedWord: "don't"), "add don’t succeeds as don't")

        // Duplicate Add
        let addDup = store.add(candidate: "apple")
        check(addDup == .duplicate("apple"), "duplicate add returns duplicate status")

        // Reload from new instance (restart simulation)
        let reloadedStore = PersonalExceptionsStore(defaults: isolatedDefaults)
        let reloadedPolicy = reloadedStore.loadPolicy()
        check(reloadedPolicy.count == 2, "reloaded policy has 2 words")
        check(reloadedPolicy.contains("apple"), "reloaded contains apple")
        check(reloadedPolicy.contains("don't"), "reloaded contains don't")

        // Remove word
        let removedPolicy = store.remove(word: "Apple")
        check(removedPolicy.count == 1, "policy after removal has 1 word")
        check(!removedPolicy.contains("apple"), "apple was removed")
        check(removedPolicy.contains("don't"), "don't remains")

        _ = store.add(candidate: "Apple")
        _ = store.add(candidate: "keep")
        let batchRemoved = store.remove(words: ["APPLE", "don’t", "missing"])
        check(batchRemoved.words == ["keep"], "batch removal canonicalizes words and preserves unselected entries")
        check(reloadedStore.loadPolicy() == batchRemoved, "batch removal persists the resulting policy")
        check(store.remove(words: []) == batchRemoved, "empty batch removal leaves policy unchanged")

        // Malformed defaults handling
        // 1. Wrong schemaVersion
        isolatedDefaults.set(["schemaVersion": 99, "words": ["corrupted"]], forKey: PersonalExceptionsStore.preferenceKey)
        check(store.loadPolicy().isEmpty, "unknown schemaVersion must default to empty policy")

        // 2. Oversized envelope (> 1,000 items)
        var oversizedWords: [String] = []
        for i in 0..<1001 {
            oversizedWords.append("word\(i)")
        }
        isolatedDefaults.set(["schemaVersion": 1, "words": oversizedWords], forKey: PersonalExceptionsStore.preferenceKey)
        check(store.loadPolicy().isEmpty, "oversized envelope (> 1,000) must default to empty policy")

        // 3. Invalid member inside bounded envelope is skipped, valid members loaded
        isolatedDefaults.set(["schemaVersion": 1, "words": ["valid", "invalid emoji 🎉", "another-valid", "1234"]], forKey: PersonalExceptionsStore.preferenceKey)
        let filteredPolicy = store.loadPolicy()
        check(filteredPolicy.count == 2, "filtered policy should load 2 valid words")
        check(filteredPolicy.contains("valid"), "contains valid")
        check(filteredPolicy.contains("another-valid"), "contains another-valid")
        isolatedDefaults.removePersistentDomain(forName: suiteName)
    }
}

runSuite("PersonalExceptions: Detector current word and layout-only suppression") {
    let detector = LayoutDetector()
    let mockDelegate = MockDetectorDelegate()
    detector.delegate = mockDelegate
    detector.currentLayout = .english
    detector.personalExceptions = PersonalExceptionsPolicy(words: ["ghbdsn", "futynf"])

    // "ghbdsn" is normally corrected from EN -> UK ("привіт"). Because it is protected, it must NOT correct.
    for char in "ghbdsn" {
        detector.addCharacter(String(char))
    }
    let res = detector.flushBuffer(boundaryCharacter: " ")
    check(res == nil, "protected word 'ghbdsn' must return nil detection")
    check(mockDelegate.results.isEmpty, "protected word must emit no delegate results")

    // "futynf" is Ukrainian "агента" typed on the English layout: a text replacement with a switch.
    // Because it is protected, neither the replacement nor the switch may happen.
    for char in "futynf" {
        detector.addCharacter(String(char))
    }
    let resLayout = detector.flushBuffer(boundaryCharacter: " ")
    check(resLayout == nil, "protected layout-only word 'futynf' must return nil")
    check(mockDelegate.results.isEmpty, "protected layout-only word must emit no switch")
}

runSuite("PersonalExceptions: Detector backward sweep barriers") {
    // 1. Run sweep stops before protected earlier word
    let detector = LayoutDetector()
    let mockDelegate = MockDetectorDelegate()
    detector.delegate = mockDelegate
    detector.currentLayout = .english
    detector.personalExceptions = PersonalExceptionsPolicy(words: ["ghbdsn"])

    // Type protected word "ghbdsn " (would be "привіт")
    for char in "ghbdsn" { detector.addCharacter(String(char)) }
    _ = detector.flushBuffer(boundaryCharacter: " ")
    check(mockDelegate.results.isEmpty, "first word is protected")

    // Type "hj,jnf " (wrong layout for Ukrainian "робота")
    for char in "hj,jnf" { detector.addCharacter(String(char)) }
    let res = detector.flushBuffer(boundaryCharacter: " ")
    check(res != nil, "second word should correct")
    if let r = res {
        // Must only correct "hj,jnf" -> "робота", NOT sweep across "ghbdsn"!
        assertEqual(r.originalWord, "hj,jnf", "sweep must not cross protected word 'ghbdsn'")
        assertEqual(r.convertedWord, "робота", "converted text must be only 'робота'")
    }

    // 2. Already converted token in journal is protected if its display or typed matches exception
    let detector2 = LayoutDetector()
    detector2.currentLayout = .english
    for char in "hj,jnf" { detector2.addCharacter(String(char)) }
    _ = detector2.flushBuffer(boundaryCharacter: " ")
    detector2.personalExceptions = PersonalExceptionsPolicy(words: ["робота"])

    for char in "ghbdsn" { detector2.addCharacter(String(char)) }
    let res2 = detector2.flushBuffer(boundaryCharacter: " ")
    check(res2 != nil, "second word should correct")
    if let r = res2 {
        assertEqual(r.originalWord, "ghbdsn", "sweep must stop before converted protected word 'робота'")
    }
}

runSuite("PersonalExceptions: Explicit triggers bypass protection") {
    let detector = LayoutDetector()
    detector.currentLayout = .english
    detector.personalExceptions = PersonalExceptionsPolicy(words: ["ghbdsn"])

    // Hotkey trigger bypasses personal exceptions
    detector.currentTrigger = .hotkey
    for char in "ghbdsn" { detector.addCharacter(String(char)) }
    let resHotkey = detector.flushBuffer(boundaryCharacter: nil)
    check(resHotkey != nil, "hotkey trigger must bypass personal exceptions")
    assertEqual(resHotkey?.convertedWord, "привіт", "hotkey must convert protected word")

    // LayoutSwitch trigger bypasses personal exceptions
    detector.currentTrigger = .layoutSwitch
    for char in "ghbdsn" { detector.addCharacter(String(char)) }
    let resSwitch = detector.flushBuffer(boundaryCharacter: nil)
    check(resSwitch != nil, "layoutSwitch trigger must bypass personal exceptions")
}

// =============================================================================
// Personal Exceptions: remediation coverage (verification of 02.1–02.3)
// =============================================================================

runSuite("PersonalExceptions: Letter rule, byte ceiling and shared tokenizer keys") {
    check(PersonalExceptionsPolicy.validate(candidate: "\u{0301}") == .failure(.noLetters), "a lone combining mark is not a letter")

    // Each Character is ạ (U+1EA1, 3 bytes) plus U+0301 (2 bytes) after NFC: 5 bytes per Character.
    let heavy = String(repeating: "a\u{0323}\u{0301}", count: 64)
    assertEqual(heavy.precomposedStringWithCanonicalMapping.count, 64, "fixture is 64 Characters")
    check(PersonalExceptionsPolicy.validate(candidate: heavy) == .failure(.byteLimitExceeded(320)), "64 Characters over 256 UTF-8 bytes are rejected")
    let atLimit = String(repeating: "a\u{0323}\u{0301}", count: 51)
    if case .success(let canonical) = PersonalExceptionsPolicy.validate(candidate: atLimit) {
        assertEqual(canonical.utf8.count, 255, "255 bytes are accepted")
    } else {
        check(false, "51 heavy Characters (255 bytes) must be accepted")
    }

    // Keys come from the detector's own tokenizers.
    assertEqual(PersonalExceptionsPolicy.deriveMatchingKey(from: "(foo)"), "foo", "brackets are stripped from the key")
    assertEqual(PersonalExceptionsPolicy.deriveMatchingKey(from: "сімʼя,"), "сім'я", "U+02BC stays inside the key, comma is stripped")
    check(PersonalExceptionsPolicy.deriveMatchingKey(from: "!?") == nil, "punctuation-only tokens have no key")
}

runSuite("PersonalExceptions: Store capacity, stored types and deterministic serialization") {
    let suiteName = "com.switchfix.tests.personal-exceptions.remediation.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    let store = PersonalExceptionsStore(defaults: defaults)
    let key = PersonalExceptionsStore.preferenceKey

    // 1,000-entry capacity on Add.
    defaults.set(["schemaVersion": 1, "words": (0..<1000).map { "w\($0)" }], forKey: key)
    assertEqual(store.loadPolicy().count, 1000, "1,000 stored entries load")
    check(store.add(candidate: "extra") == .invalid(.capacityExceeded), "Add beyond 1,000 entries reports capacity")
    check(store.add(candidate: "w7") == .duplicate("w7"), "duplicate Add at capacity stays a harmless no-op")
    assertEqual(store.loadPolicy().count, 1000, "capacity rejection does not change the stored list")

    // Malformed types are unreadable and are not overwritten by loading.
    defaults.set(["schemaVersion": 1, "words": "foo"], forKey: key)
    check(store.loadPolicyReportingIssue().issue == .unreadable, "words of the wrong type are unreadable")
    defaults.set(["foo", "bar"], forKey: key)
    check(store.loadPolicyReportingIssue().issue == .unreadable, "an envelope of the wrong type is unreadable")
    _ = store.loadPolicy()
    check((defaults.array(forKey: key) as? [String]) == ["foo", "bar"], "loading never overwrites an unreadable value")
    defaults.set(["schemaVersion": 99, "words": ["corrupted"]], forKey: key)
    check(store.loadPolicyReportingIssue() == (PersonalExceptionsPolicy.empty, .unreadable), "unknown version is unreadable and loads nothing")

    // Non-string and invalid members are skipped and reported.
    defaults.set(["schemaVersion": 1, "words": ["valid", 42, "two words", "valid"]], forKey: key)
    let mixed = store.loadPolicyReportingIssue()
    check(mixed.policy == PersonalExceptionsPolicy(words: ["valid"]), "valid members load and duplicates collapse")
    check(mixed.issue == .skippedEntries(2), "skipped members are counted for the Settings message")
    check(store.loadPolicyReportingIssue().policy.count == 1, "reading twice gives the same result")

    // Deterministic serialization: insertion order does not matter.
    defaults.removeObject(forKey: key)
    check(store.loadPolicyReportingIssue().issue == nil, "empty storage reports no issue")
    _ = store.add(candidate: "zebra")
    _ = store.add(candidate: "Apple")
    _ = store.add(candidate: "mango")
    let stored = defaults.dictionary(forKey: key)
    check((stored?["words"] as? [String]) == ["apple", "mango", "zebra"], "words are stored sorted and canonical")
    check((stored?["schemaVersion"] as? Int) == 1, "schema version is stored")
    check(Set(stored?.keys.map { $0 } ?? []) == ["schemaVersion", "words"], "nothing else is stored")

    defaults.removePersistentDomain(forName: suiteName)
    check(UserDefaults(suiteName: suiteName)?.object(forKey: key) == nil, "isolated defaults are removed after the test")
}

runSuite("PersonalExceptions: Protected word keeps its punctuation and documented collision") {
    let control = LayoutDetector()
    control.currentLayout = .english
    let corrected = flushWord(control, "kj,")
    assertEqual(corrected?.convertedWord, "лоб", "control: 'kj,' is corrected to 'лоб' without exceptions")

    let detector = LayoutDetector()
    detector.currentLayout = .english
    detector.personalExceptions = PersonalExceptionsPolicy(words: ["kj"])
    check(flushWord(detector, "kj,") == nil, "protecting 'kj' also leaves 'kj,' as typed (documented trade-off)")

    let quoted = LayoutDetector()
    quoted.currentLayout = .english
    quoted.personalExceptions = PersonalExceptionsPolicy(words: ["ghbdsn"])
    check(flushWord(quoted, "ghbdsn.") == nil, "protected word before a period is left as typed")
    check(flushWord(quoted, "Ghbdsn,") == nil, "case variant before a comma is left as typed")
}

runSuite("PersonalExceptions: Layout-only prediction suppression") {
    func desynchronizedDetector() -> LayoutDetector {
        let detector = LayoutDetector()
        detector.currentLayout = .english
        detector.activeSourceSupportedLayouts = [.english]
        detector.allowedLayouts = [.english, .ukrainian]
        return detector
    }
    let control = flushWord(desynchronizedDetector(), "агента")
    check(control != nil && control?.originalWord == control?.convertedWord && control?.shouldSwitchLayout == true, "control: Cyrillic captured under English is a layout-only switch")

    let detector = desynchronizedDetector()
    detector.personalExceptions = PersonalExceptionsPolicy(words: ["агента"])
    check(flushWord(detector, "агента") == nil, "a protected word produces no layout-only switch")
}

runSuite("PersonalExceptions: Protected word does not vote toward a later switch") {
    func detector(_ policy: PersonalExceptionsPolicy) -> LayoutDetector {
        let detector = LayoutDetector()
        detector.currentLayout = .ukrainian
        detector.ukrainianFromVariant = .legacy
        detector.personalExceptions = policy
        return detector
    }
    let control = detector(.empty)
    _ = flushWord(control, "фил")
    check(flushWord(control, "ьу")?.shouldSwitchLayout == true, "control: two agreeing short words switch the layout")

    let protected = detector(PersonalExceptionsPolicy(words: ["ше"]))
    assertEqual(flushWord(protected, "фил")?.convertedWord, "ask", "first short word converts without switching")
    check(flushWord(protected, "ше") == nil, "protected short word is left as typed")
    let afterProtected = flushWord(protected, "ьу")
    assertEqual(afterProtected?.originalWord, "ьу", "the sweep does not reach the protected word")
    check(afterProtected?.shouldSwitchLayout == false, "the protected word resets pending switch confirmations")
}

runSuite("PersonalExceptions: Barrier at run start, middle, end and beside converted text") {
    func sequence(_ policy: PersonalExceptionsPolicy, boundary: String = " ") -> [DetectionResult?] {
        let detector = LayoutDetector()
        detector.currentLayout = .ukrainian
        detector.personalExceptions = policy
        return ["філ", "ьу", "ьщку"].map { word in
            detector.discardBuffer()
            for char in word { detector.addCharacter(String(char)) }
            return detector.flushBuffer(boundaryCharacter: boundary)
        }
    }

    let control = sequence(.empty)
    assertEqual(control[2]?.originalWord, "філ me ьщку", "control: the confirming word sweeps back over the run")

    let start = sequence(PersonalExceptionsPolicy(words: ["філ"]))
    assertEqual(start[1]?.convertedWord, "me", "run start protected: the short word still converts")
    assertEqual(start[2]?.originalWord, "ьщку", "run start protected: the sweep stops before 'філ'")
    assertEqual(start[2]?.convertedWord, "more")

    let middle = sequence(PersonalExceptionsPolicy(words: ["ьу"]))
    check(middle[1] == nil, "run middle protected: the protected word is left as typed")
    assertEqual(middle[2]?.originalWord, "ьщку", "run middle protected: the sweep stops before 'ьу'")

    let end = sequence(PersonalExceptionsPolicy(words: ["ьщку"]))
    check(end[0] == nil, "run end protected: 'філ' stays as typed")
    assertEqual(end[1]?.convertedWord, "me")
    check(end[2] == nil, "run end protected: the protected word triggers no sweep")

    // 'ьу' was converted to 'me' before the confirming word; protecting its on-screen
    // spelling must stop the sweep from deleting and retyping it.
    let display = sequence(PersonalExceptionsPolicy(words: ["me"]))
    assertEqual(display[1]?.convertedWord, "me", "typed 'ьу' is not protected, so it converts")
    assertEqual(display[2]?.originalWord, "ьщку", "the sweep stops before the converted text 'me'")
    assertEqual(display[2]?.convertedWord, "more")

    let newlineControl = sequence(.empty, boundary: "\n")
    let newlineMiddle = sequence(PersonalExceptionsPolicy(words: ["ьу"]), boundary: "\n")
    check(newlineMiddle[1] == nil, "newline boundary: protected word is left as typed")
    check(!(newlineMiddle[2]?.originalWord.contains("ьу") ?? false), "newline boundary: the protected word is never in a replacement span")
    check(newlineControl[2] != nil, "newline control: the confirming word still corrects")
}

runSuite("PersonalExceptions: Empty-policy parity") {
    let words = ["філ", "ьу", "ьщку", "ghbdsn", "hj,jnf", "туче", "ьщку", "kj,", "агента"]
    func results(_ policy: PersonalExceptionsPolicy) -> [String] {
        let detector = LayoutDetector()
        detector.currentLayout = .ukrainian
        detector.personalExceptions = policy
        return words.map { word in
            guard let r = flushWord(detector, word) else { return "nil" }
            return "\(r.originalWord)->\(r.convertedWord)|\(r.targetLayout.rawValue)|\(r.shouldSwitchLayout)"
        }
    }
    assertEqual(results(.empty), results(PersonalExceptionsPolicy(words: ["unrelated"])), "an unrelated exception changes no detection")
}

// =============================================================================
// Hebrew (he_IL)
// =============================================================================

/// The real macOS keyboard layout for `inputSourceID`, if installed, as a Carbon source.
func installedInputSource(_ inputSourceID: String) -> TISInputSource? {
    let filter = [kTISPropertyInputSourceID as String: inputSourceID] as CFDictionary
    let sources = TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource]
    return sources?.first
}

/// A detector on an English keyboard with the given non-Latin layouts enabled.
func makeHebrewTestDetector(
    current: Layout = .english,
    allowed: Set<Layout> = [.english, .hebrew],
    lastNonLatin: Layout? = nil,
    preferredCyrillic: Layout? = nil
) -> LayoutDetector {
    let detector = LayoutDetector()
    detector.currentLayout = current
    detector.currentInputSourceID = "com.apple.keylayout.\(current == .hebrew ? "Hebrew" : "ABC")"
    detector.activeSourceSupportedLayouts = [current]
    detector.allowedLayouts = allowed
    detector.preferredSourceIDProvider = { _ in nil }
    detector.lastNonLatinLayout = lastNonLatin
    detector.preferredCyrillicLayout = preferredCyrillic
    return detector
}

runSuite("Hebrew: EN → HE letters, final letters and punctuation keys") {
    // Goal: English keystrokes become the Hebrew letters on the same physical keys.
    assertEqual(LayoutMapper.convert("akuo", from: .english, to: .hebrew), "שלום", "akuo is שלום")
    assertEqual(LayoutMapper.convert(",usv", from: .english, to: .hebrew), "תודה", "',usv' is תודה (ת on the comma key)")
    assertEqual(LayoutMapper.convert("hartk", from: .english, to: .hebrew), "ישראל")
    // Final forms are their own keys: ך ם ן ף ץ
    assertEqual(LayoutMapper.convert("l", from: .english, to: .hebrew), "ך")
    assertEqual(LayoutMapper.convert("o", from: .english, to: .hebrew), "ם")
    assertEqual(LayoutMapper.convert("i", from: .english, to: .hebrew), "ן")
    assertEqual(LayoutMapper.convert(";", from: .english, to: .hebrew), "ף")
    assertEqual(LayoutMapper.convert(".", from: .english, to: .hebrew), "ץ")
    // Uppercase Latin maps like lowercase (the Hebrew layout has no shifted letters)
    assertEqual(LayoutMapper.convert("AKUO", from: .english, to: .hebrew), "שלום")
    assertEqual(LayoutMapper.convert("Akuo", from: .english, to: .hebrew), "שלום")
    // Digits are untouched
    assertEqual(LayoutMapper.convert("a1b2", from: .english, to: .hebrew), "ש1נ2")
}

runSuite("Hebrew: HE → EN letters and final letters") {
    // Goal: Hebrew typed by mistake on a Hebrew keyboard converts back to the English keys.
    assertEqual(LayoutMapper.convert("שלום", from: .hebrew, to: .english), "akuo")
    assertEqual(LayoutMapper.convert("יקךךם", from: .hebrew, to: .english), "hello")
    assertEqual(LayoutMapper.convert("ךםןףץ", from: .hebrew, to: .english), "loi;.")
    assertEqual(LayoutMapper.convert("תודה", from: .hebrew, to: .english), ",usv")
}

runSuite("Hebrew: every lowercase Latin key round-trips through Hebrew") {
    for ch in "abcdefghijklmnopqrstuvwxyz,./;'[]`" {
        let word = String(ch)
        let he = LayoutMapper.convert(word, from: .english, to: .hebrew)
        assert(he != word, "'\(word)' should have a Hebrew key")
        assertEqual(LayoutMapper.convert(he, from: .hebrew, to: .english), word, "round trip of '\(word)'")
    }
}

runSuite("Hebrew: mapping matches the installed macOS Hebrew layout (UCKeyTranslate oracle)") {
    // Goal: the hand-written table equals what the real Hebrew keyboard types on the same keys.
    guard let hebrew = installedInputSource("com.apple.keylayout.Hebrew"),
          let us = installedInputSource("com.apple.keylayout.US") else {
        print("  SKIP: Hebrew or US keyboard layout not installed on this machine")
        return
    }
    let heProvider = CarbonTISPropertyAdapter(source: hebrew)
    let usProvider = CarbonTISPropertyAdapter(source: us)
    // ANSI keycodes of the letter, punctuation and digit rows
    let keyCodes: [UInt16] = [12, 13, 14, 15, 17, 16, 32, 34, 31, 35, 0, 1, 2, 3, 5, 4, 38, 40, 37, 41, 39,
                              6, 7, 8, 9, 11, 45, 46, 43, 47, 44, 50, 33, 30, 18, 19, 20, 21, 23, 22, 26, 28, 25, 29, 27, 24]
    var compared = 0
    for keyCode in keyCodes {
        for (modifiers, label) in [(UInt32(0), "unshifted"), (UInt32(2), "shifted")] {
            guard let latin = usProvider.translatedCharacter(keyCode: keyCode, modifierKeyState: modifiers),
                  let real = heProvider.translatedCharacter(keyCode: keyCode, modifierKeyState: modifiers) else { continue }
            // Shifted letters on the Hebrew layout are niqqud/quotes; we map uppercase like lowercase.
            if modifiers == 2 && latin.isLetter { continue }
            // Backslash types a combining mark, not a letter or punctuation we convert.
            if keyCode == 42 { continue }
            let mapped = LayoutMapper.convert(String(latin), from: .english, to: .hebrew)
            assertEqual(mapped, String(real), "\(label) key \(keyCode) '\(latin)' should type '\(real)' on Hebrew")
            compared += 1
        }
    }
    assert(compared > 60, "oracle should compare the full key set, compared \(compared)")
    print("  oracle compared \(compared) key states")
}

runSuite("Hebrew: ScriptAnalyzer recognises Hebrew") {
    assertEqual(ScriptAnalyzer.scriptKind(for: "שלום"), .hebrew)
    assertEqual(ScriptAnalyzer.scriptKind(for: "hello"), .latin)
    assertEqual(ScriptAnalyzer.scriptKind(for: "helloשלום"), .mixed)
    assertEqual(ScriptAnalyzer.scriptKind(for: "привіт"), .cyrillic)
    assertEqual(ScriptAnalyzer.scriptKind(for: "שלוםпривіт"), .mixed)
    assert(ScriptAnalyzer.containsMixedScripts("helloשלום"), "Latin + Hebrew is mixed")
    assert(ScriptAnalyzer.containsMixedScripts("שלוםпривіт"), "Hebrew + Cyrillic is mixed")
    assert(!ScriptAnalyzer.containsMixedScripts("שלום"), "pure Hebrew is not mixed")
    assert(!ScriptAnalyzer.containsMixedScripts("привіт"), "pure Cyrillic is not mixed")
    assert(ScriptAnalyzer.containsScript(for: .hebrew, in: "שלום"), "Hebrew text is eligible when switching from Hebrew")
    assert(!ScriptAnalyzer.containsScript(for: .english, in: "שלום"), "Hebrew text is not English")
    assertEqual(
        ScriptAnalyzer.resolvedSourceLayout(for: "שלום", currentLayout: .english, allowedLayouts: [.english, .hebrew]),
        .hebrew,
        "Hebrew script resolves to the Hebrew layout"
    )
}

runSuite("Hebrew: pairing rules allow EN↔HE, forbid HE↔Cyrillic and UK↔RU") {
    let all: Set<Layout> = [.english, .ukrainian, .russian, .hebrew]
    func eligible(_ target: Layout, from source: Layout, current: Layout, preferred: Layout? = nil) -> Bool {
        LayoutMapper.isEligibleTarget(target, source: source, allowed: all, current: current, activeSourceSupported: [current], preferredCyrillic: preferred)
    }
    assert(eligible(.hebrew, from: .english, current: .english), "EN → HE allowed with no history")
    assert(eligible(.english, from: .hebrew, current: .hebrew), "HE → EN allowed")
    assert(!eligible(.russian, from: .hebrew, current: .hebrew), "HE → RU forbidden")
    assert(!eligible(.ukrainian, from: .hebrew, current: .hebrew), "HE → UK forbidden")
    assert(!eligible(.hebrew, from: .russian, current: .russian), "RU → HE forbidden")
    assert(!eligible(.hebrew, from: .ukrainian, current: .ukrainian), "UK → HE forbidden")
    assert(!eligible(.russian, from: .ukrainian, current: .ukrainian), "UK → RU forbidden")
    assert(!eligible(.ukrainian, from: .russian, current: .russian), "RU → UK forbidden")
    assert(eligible(.hebrew, from: .english, current: .english, preferred: .russian), "Hebrew is not blocked by a Cyrillic preference")
    assert(!eligible(.ukrainian, from: .english, current: .english, preferred: .russian), "Cyrillic preference still limits Cyrillic targets")
    assert(!eligible(.russian, from: .english, current: .hebrew), "while on Hebrew, English text never goes to Russian")

    assertEqual(LayoutMapper.convert("שלום", from: .hebrew, to: .russian), "שלום", "HE → RU leaves text alone")
    assertEqual(LayoutMapper.convert("שלום", from: .hebrew, to: .ukrainian), "שלום", "HE → UK leaves text alone")
    assertEqual(LayoutMapper.convert("привет", from: .russian, to: .hebrew), "привет", "RU → HE leaves text alone")
    assertEqual(LayoutMapper.convert("привіт", from: .ukrainian, to: .hebrew), "привіт", "UK → HE leaves text alone")
    assertEqual(LayoutMapper.convertToAlternatives("שלום", from: .hebrew).map(\.0), [.english], "Hebrew only converts to English")
}

runSuite("Hebrew: layout metadata") {
    assertEqual(Layout.hebrew.displayName, "Hebrew")
    assert(!Layout.hebrew.isCyrillic, "Hebrew is not Cyrillic")
    assert(Layout.hebrew.isNonLatin, "Hebrew is non-Latin")
    assertEqual(Layout.hebrew.inputSourceIDs, ["keylayout.Hebrew", "keylayout.Hebrew-PC"])
    assert(Layout.hebrew.matches(sourceID: "com.apple.keylayout.Hebrew"), "Hebrew source id matches")
    assert(Layout.hebrew.matches(sourceID: "com.apple.keylayout.Hebrew-PC"), "Hebrew-PC source id matches")
    assert(!Layout.hebrew.matches(sourceID: "com.apple.keylayout.Hebrew-QWERTY"), "phonetic Hebrew-QWERTY is not the standard layout")
    assert(!Layout.english.matches(sourceID: "com.apple.keylayout.Hebrew"), "Hebrew is not English")
}

runSuite("Hebrew: input source discovery by ISO code, name and key probe") {
    let byIso = InputSourceDiscoveryEngine.classify(provider: MockInputSourcePropertyReader(
        id: "com.apple.keylayout.Hebrew", localizedName: "Hebrew", languages: ["he", "yi"]
    ))
    assertEqual(byIso?.supportedLayouts, Set([.hebrew]), "ISO 'he' is Hebrew")
    let legacyIso = InputSourceDiscoveryEngine.classify(provider: MockInputSourcePropertyReader(
        id: "com.third.layout.x", localizedName: "Custom", languages: ["iw"]
    ))
    assertEqual(legacyIso?.supportedLayouts, Set([.hebrew]), "legacy ISO 'iw' is Hebrew")
    let byName = InputSourceDiscoveryEngine.classify(provider: MockInputSourcePropertyReader(
        id: "com.third.layout.heb1", localizedName: "My Hebrew Layout"
    ))
    assertEqual(byName?.supportedLayouts, Set([.hebrew]), "name containing 'Hebrew' is Hebrew")
    let byProbe = InputSourceDiscoveryEngine.classify(provider: MockInputSourcePropertyReader(
        id: "com.third.layout.zzz", localizedName: "Typographic", unshiftedKeys: [0: "ש", 12: "/", 1: "ד"]
    ))
    assertEqual(byProbe?.supportedLayouts, Set([.hebrew]), "UCKeyTranslate probe: ש on the A key is Hebrew")
    let phonetic = InputSourceDiscoveryEngine.classify(provider: MockInputSourcePropertyReader(
        id: "com.apple.keylayout.Hebrew-QWERTY", localizedName: "Hebrew - QWERTY", languages: ["he", "yi"],
        unshiftedKeys: [0: "א", 12: "ק", 1: "ס"]
    ))
    assert(phonetic == nil, "phonetic Hebrew-QWERTY is neither Hebrew (wrong key map) nor English")
    let english = InputSourceDiscoveryEngine.classify(provider: MockInputSourcePropertyReader(
        id: "com.apple.keylayout.ABC", localizedName: "ABC", languages: ["en"], unshiftedKeys: [0: "a", 12: "q"]
    ))
    assertEqual(english?.supportedLayouts, Set([.english]), "English stays English")
}

runSuite("Hebrew: dictionary loads and validates words") {
    // Goal: the Hebrew word list is loaded and ordinary words are recognised.
    let validator = WordValidator.shared
    for word in ["שלום", "תודה", "ישראל", "מחשב", "חברת", "ספרים", "כלב", "בית", "אני", "לא"] {
        assert(validator.isValidWord(word, language: .hebrew), "'\(word)' should be valid Hebrew")
    }
    for word in ["hello", "привет", "שלוםhello", "בדגבדג", "צצצצ"] {
        assert(!validator.isValidWord(word, language: .hebrew), "'\(word)' should not be valid Hebrew")
    }
    assert(!validator.isValidWord("שלום", language: .english), "Hebrew is not valid English")
    assert(!validator.isValidWord("שלום", language: .russian), "Hebrew is not valid Russian")
    assert(!validator.isValidWord("hello", language: .hebrew), "English is not valid Hebrew")
    // overrides/he_IL_allow.txt
    assert(validator.isValidWord("בבקשה", language: .hebrew), "allow-list word 'בבקשה' is valid")
    // Short words
    assert(validator.isValidWord("לא", language: .hebrew), "short word 'לא' is valid")
    assert(!validator.isValidWord("צץ", language: .hebrew), "unknown 2-letter string is rejected")
}

runSuite("Hebrew: prefix letters ו ה ב ל מ ש כ are stripped, without false positives") {
    // Goal: "בבית" (in the house) is accepted because "בית" (house) is a word, but junk is not.
    let validator = WordValidator.shared
    for word in ["והבית", "בבית", "לשלום", "ושלום", "מבית", "כבית", "שבית", "וכלב"] {
        // only words whose stem exists and whose prefix chain is 1-2 letters
        let letters = Array(word)
        let stems = [String(letters.dropFirst(1)), String(letters.dropFirst(2))]
        let hasStem = stems.contains { validator.isExactWord($0, language: .hebrew) && $0.count >= 3 }
        if hasStem {
            assert(validator.isValidWord(word, language: .hebrew), "'\(word)' = prefix + valid stem should be valid")
        }
    }
    assert(validator.isValidWord("בבית", language: .hebrew), "ב + בית")
    assert(validator.isValidWord("והבית", language: .hebrew), "ו + ה + בית (two prefixes)")
    assert(validator.isValidWord("לשלום", language: .hebrew), "ל + שלום")
    // Not accepted
    assert(!validator.isValidWord("ההההשלום", language: .hebrew), "more than two prefixes is rejected")
    assert(!validator.isValidWord("בלשלום", language: .hebrew), "two prefixes not in conjunction + prefix order are rejected")
    assert(!validator.isValidWord("גשלום", language: .hebrew), "ג is not a prefix letter")
    assert(!validator.isValidWord("בדגבד", language: .hebrew), "prefix + non-word stem is rejected")
    assert(!validator.isValidWord("בצץ", language: .hebrew), "prefix + 2-letter non-word stem is rejected")
    assert(!validator.isValidWord("ושץ", language: .hebrew), "prefix + unknown short stem is rejected")
    // Stem length >= 2: a prefix alone is never a word through stripping
    assert(!validator.isValidWord("וו", language: .hebrew) || validator.isExactWord("וו", language: .hebrew), "prefix-only strings are not validated by stripping")
    // False-positive rate over pseudo-random Hebrew-letter strings stays low
    var seed: UInt64 = 0x9E3779B97F4A7C15
    func next() -> UInt64 { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return seed >> 33 }
    let letters = Array("אבגדהוזחטיכלמנסעפצקרשת")
    // Only strings that are NOT exact dictionary words count: the dictionary itself is dense
    // (about 6% of random 5-letter strings are real Hspell forms; 4-letter strings with one prefix hit 6% because 27% of 3-letter strings are words), prefix stripping must add little.
    var acceptedByPrefixOnly = 0
    var nonWords = 0
    for _ in 0..<20000 {
        let length = 5 + Int(next() % 2)
        let junk = String((0..<length).map { _ in letters[Int(next() % UInt64(letters.count))] })
        if validator.isExactWord(junk, language: .hebrew) { continue }
        nonWords += 1
        if validator.isValidWord(junk, language: .hebrew) { acceptedByPrefixOnly += 1 }
    }
    let rate = Double(acceptedByPrefixOnly) / Double(nonWords)
    assert(rate < 0.02, "prefix stripping accepted \(rate) of random 5-6 letter non-words, expected < 2%")
    print("  prefix-stripping false-positive rate on random non-words: \(String(format: "%.2f", rate * 100))%")
}

runSuite("Hebrew: detector converts English keystrokes of a Hebrew word") {
    // Goal: typing 'akuo' on an English keyboard gives שלום once the word is finished.
    let detector = makeHebrewTestDetector()
    let result = flushWord(detector, "akuo,")  // trailing ',' = ת
    // Here ',' is a letter key (ת): the word is שלומת, which is not a word — nothing happens.
    assert(result == nil || result?.convertedWord != "שלום", "a letter-key comma is part of the word")

    let plain = flushWord(makeHebrewTestDetector(), "akuo")
    assertEqual(plain?.targetLayout, .hebrew, "'akuo' targets Hebrew")
    assertEqual(plain?.convertedWord, "שלום", "'akuo' becomes שלום")
    assertEqual(plain?.originalWord, "akuo")
    // ALL-CAPS Latin is treated as an English acronym and left alone by automatic correction (existing guard);
    // the hotkey path still converts it, and the mapper itself is case-insensitive (tested above).
    assert(flushWord(makeHebrewTestDetector(), "AKUO") == nil, "ALL-CAPS Latin stays untouched by automatic correction")
    let capitalised = flushWord(makeHebrewTestDetector(), "Akuo")
    assertEqual(capitalised?.convertedWord, "שלום", "a capitalised word gets no case change in Hebrew")
    let withFinal = flushWord(makeHebrewTestDetector(), "hartk")
    assertEqual(withFinal?.convertedWord, "ישראל", "'hartk' becomes ישראל")
}

runSuite("Hebrew: Hebrew typed on a Hebrew keyboard that should have been English") {
    // Goal: 'hello' typed while the Hebrew layout is active is converted back to English.
    let detector = makeHebrewTestDetector(current: .hebrew)
    let result = flushWord(detector, "יקךךם")
    assertEqual(result?.targetLayout, .english)
    assertEqual(result?.convertedWord, "hello")
    // A real Hebrew word under the Hebrew layout is left alone
    assert(flushWord(makeHebrewTestDetector(current: .hebrew), "שלום") == nil, "valid Hebrew on Hebrew layout is untouched")
}

runSuite("Hebrew: letters on punctuation keys at word edges") {
    // Goal: ת ץ ף sit on , . ; keys, so Hebrew words may start or end with a "punctuation" key.
    let ending = flushWord(makeHebrewTestDetector(), "jcr,")  // חברת
    assertEqual(ending?.convertedWord, "חברת", "word ending in ת typed with ',' is converted whole")
    let starting = flushWord(makeHebrewTestDetector(), ",usv")  // תודה
    assertEqual(starting?.convertedWord, "תודה", "word starting with ת typed with ',' is converted whole")
    let finalPe = flushWord(makeHebrewTestDetector(), "xpr;")  // ספרף is not a word: a trailing ף key is part of the word, not punctuation
    assert(finalPe == nil, "a ';' (ף) key is a letter, so a non-word ending in it is left alone")
    let hello = flushWord(makeHebrewTestDetector(), "hello,")
    assert(hello == nil, "'hello,' keeps its comma and stays English")
    let helloDot = flushWord(makeHebrewTestDetector(), "hello.")
    assert(helloDot == nil, "'hello.' stays English")
    // On a Hebrew keyboard, English 'hello.' is typed as יקךךםץ: the final ץ is the period key
    let reverse = flushWord(makeHebrewTestDetector(current: .hebrew), "יקךךםץ")
    assertEqual(reverse?.convertedWord, "hello.", "English word with a period typed on Hebrew converts with the period")
    // Short tokens ending in a punctuation key are not converted on thin evidence
    assert(flushWord(makeHebrewTestDetector(current: .hebrew), "םכץ") == nil, "short Hebrew-layout token ending in a punctuation key is left alone")
}

runSuite("Hebrew: bare punctuation keys never switch the layout") {
    for key in [",", ".", "/", "'", ";", "[", "]", "`", ",.", "';", "[]"] {
        let detector = makeHebrewTestDetector()
        assert(flushWord(detector, key) == nil, "bare '\(key)' must not be converted to Hebrew")
    }
    // Even after valid English, a bare punctuation key stays put
    let detector = makeHebrewTestDetector()
    _ = flushWord(detector, "hello")
    assert(flushWord(detector, ",") == nil, "bare ',' after English text stays")
    // Under a Hebrew layout, a bare punctuation token does not produce English letters either
    let hebrew = makeHebrewTestDetector(current: .hebrew)
    for key in ["ת", "ץ", "ף", ".", ","] {
        assert(flushWord(hebrew, key) == nil, "bare '\(key)' on Hebrew layout must not switch")
    }
}

runSuite("Hebrew: geresh and gershayim stay inside words") {
    assertEqual(KeyboardMonitor.capturedKind(forText: "\u{05F3}"), .character("\u{05F3}"), "geresh is part of a word")
    assertEqual(KeyboardMonitor.capturedKind(forText: "\u{05F4}"), .character("\u{05F4}"), "gershayim is part of a word")
    assertEqual(KeyboardMonitor.capturedKind(forText: "!"), .boundary("!"), "control: '!' is still a boundary")
}

runSuite("Hebrew: valid English words are untouched when Hebrew is enabled") {
    // Each of these English words also reads as a valid Hebrew word on the same keys.
    for word in ["abut", "achy", "arch", "aura", "bake", "hello", "world", "about", "house"] {
        let detector = makeHebrewTestDetector()
        assert(flushWord(detector, word) == nil, "English '\(word)' must stay English")
    }
    // Uppercase English is untouched too
    assert(flushWord(makeHebrewTestDetector(), "Hello") == nil, "'Hello' stays English")
    // Four English words in a row, then a Hebrew-looking one still converts on its own
    let detector = makeHebrewTestDetector()
    for word in ["this", "is", "a", "test"] { assert(flushWord(detector, word) == nil, "'\(word)' stays English") }
}

runSuite("Hebrew: prefixed Hebrew word accepted by the detector") {
    // Goal: 'והבית' ("and the house") typed on an English keyboard converts although only 'בית' is in the list.
    let result = flushWord(makeHebrewTestDetector(), "uvch,")
    assertEqual(result?.targetLayout, .hebrew)
    assertEqual(result?.convertedWord, "והבית")
}

runSuite("Hebrew: ambiguity between Hebrew and a Cyrillic layout") {
    // 'vfhr' is הכיר in Hebrew and 'марк' in Russian: both are real words.
    let allowed: Set<Layout> = [.english, .hebrew, .russian]
    let hebrewLast = flushWord(makeHebrewTestDetector(allowed: allowed, lastNonLatin: .hebrew, preferredCyrillic: .russian), "vfhr")
    assertEqual(hebrewLast?.targetLayout, .hebrew, "both validate: last-used Hebrew wins")
    assertEqual(hebrewLast?.convertedWord, "הכיר")
    let russianLast = flushWord(makeHebrewTestDetector(allowed: allowed, lastNonLatin: .russian, preferredCyrillic: .russian), "vfhr")
    assertEqual(russianLast?.targetLayout, .russian, "both validate: last-used Russian wins")
    assertEqual(russianLast?.convertedWord, "марк")
    // Only one dictionary validates: it wins regardless of the last-used layout
    let onlyHebrew = flushWord(makeHebrewTestDetector(allowed: allowed, lastNonLatin: .russian, preferredCyrillic: .russian), "akuo")
    assertEqual(onlyHebrew?.targetLayout, .hebrew, "'akuo' is only Hebrew, even though Russian was used last")
    let onlyRussian = flushWord(makeHebrewTestDetector(allowed: allowed, lastNonLatin: .hebrew, preferredCyrillic: .russian), "ghbdtn")
    assertEqual(onlyRussian?.targetLayout, .russian, "'ghbdtn' is only Russian, even though Hebrew was used last")
    assertEqual(onlyRussian?.convertedWord, "привет")
}

runSuite("Hebrew: no conversion between Hebrew and Cyrillic in the detector") {
    for current in [Layout.russian, .ukrainian] {
        let detector = makeHebrewTestDetector(current: current, allowed: [.english, .ukrainian, .russian, .hebrew])
        let result = flushWord(detector, "שלום")
        assert(result == nil || (result?.targetLayout != .russian && result?.targetLayout != .ukrainian),
               "Hebrew text under \(current.rawValue) must not become Cyrillic")
    }
    let hebrew = makeHebrewTestDetector(current: .hebrew, allowed: [.english, .ukrainian, .russian, .hebrew])
    let result = flushWord(hebrew, "привет")
    assert(result == nil || (result?.targetLayout != .hebrew), "Cyrillic text under Hebrew must not become Hebrew")
    assert(flushWord(makeHebrewTestDetector(allowed: [.english, .hebrew]), "helloשלום") == nil, "mixed Latin + Hebrew is skipped")
}

// =============================================================================
// Performance
// =============================================================================

runDictionaryPerformanceSuites()

// =============================================================================
// Summary
// =============================================================================

print("\n========================================")
print("Results: \(passed) passed, \(failed) failed")
if failed > 0 {
    print("TESTS FAILED")
    exit(1)
} else {
    print("ALL TESTS PASSED")
}
