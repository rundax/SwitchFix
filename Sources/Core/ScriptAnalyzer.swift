import Foundation

public enum ScriptKind {
    case latin
    case cyrillic
    case hebrew
    case mixed
    case unknown
}

public struct ScriptAnalyzer {
    public static let latinLowercaseRange: ClosedRange<UInt32> = 0x0061...0x007A
    public static let latinUppercaseRange: ClosedRange<UInt32> = 0x0041...0x005A
    public static let cyrillicRange: ClosedRange<UInt32> = 0x0400...0x052F
    public static let hebrewRange: ClosedRange<UInt32> = 0x0590...0x05FF

    /// Check whether a string mixes letters from more than one script (Latin, Cyrillic, Hebrew).
    public static func containsMixedScripts(_ text: String) -> Bool {
        var seen = 0
        var found: UInt8 = 0
        for scalar in text.unicodeScalars {
            let value = scalar.value
            let bit: UInt8
            if (value >= 0x0041 && value <= 0x005A) || (value >= 0x0061 && value <= 0x007A) {
                bit = 1
            } else if value >= 0x0400 && value <= 0x04FF {
                bit = 2
            } else if hebrewRange.contains(value) {
                bit = 4
            } else {
                continue
            }
            if found & bit == 0 {
                found |= bit
                seen += 1
                if seen > 1 { return true }
            }
        }
        return false
    }

    public static func scriptKind(for text: String) -> ScriptKind {
        var hasLatin = false
        var hasCyrillic = false
        var hasHebrew = false

        for scalar in text.unicodeScalars where scalar.properties.isAlphabetic {
            let value = scalar.value
            if latinLowercaseRange.contains(value) || latinUppercaseRange.contains(value) {
                hasLatin = true
            } else if cyrillicRange.contains(value) {
                hasCyrillic = true
            } else if hebrewRange.contains(value) {
                hasHebrew = true
            }
            if (hasLatin ? 1 : 0) + (hasCyrillic ? 1 : 0) + (hasHebrew ? 1 : 0) > 1 {
                return .mixed
            }
        }

        if hasLatin { return .latin }
        if hasCyrillic { return .cyrillic }
        if hasHebrew { return .hebrew }
        return .unknown
    }

    public static func containsScript(for layout: Layout, in text: String) -> Bool {
        switch (layout, scriptKind(for: text)) {
        case (.english, .latin),
             (.english, .mixed),
             (.ukrainian, .cyrillic),
             (.ukrainian, .mixed),
             (.russian, .cyrillic),
             (.russian, .mixed),
             (.hebrew, .hebrew),
             (.hebrew, .mixed):
            return true
        default:
            return false
        }
    }

    public static func inferCyrillicLayout(for word: String, allowedLayouts: Set<Layout>) -> Layout? {
        let hasUkrainian = allowedLayouts.contains(.ukrainian)
        let hasRussian = allowedLayouts.contains(.russian)
        
        var isUk = false
        var isRu = false
        
        for scalar in word.unicodeScalars {
            switch scalar.value {
            case 0x0456, 0x0406, // і, І
                 0x0457, 0x0407, // ї, Ї
                 0x0454, 0x0404, // є, Є
                 0x0491, 0x0490: // ґ, Ґ
                isUk = true
            case 0x044B, 0x042B, // ы, Ы
                 0x044D, 0x042D, // э, Э
                 0x0451, 0x0401, // ё, Ё
                 0x044A, 0x042A: // ъ, Ъ
                isRu = true
            default: break
            }
        }

        if isUk && hasUkrainian { return .ukrainian }
        if isRu && hasRussian { return .russian }

        if hasUkrainian && !hasRussian { return .ukrainian }
        if hasRussian && !hasUkrainian { return .russian }
        if hasUkrainian { return .ukrainian }
        if hasRussian { return .russian }
        return nil
    }

    public static func resolvedSourceLayout(
        for word: String,
        currentLayout: Layout,
        allowedLayouts: Set<Layout>,
        activeSourceSupportedLayouts: Set<Layout> = []
    ) -> Layout {
        let script = scriptKind(for: word)
        switch script {
        case .latin:
            if allowedLayouts.contains(.english) {
                return .english
            }
            return currentLayout
        case .cyrillic:
            if currentLayout == .ukrainian || currentLayout == .russian {
                return currentLayout
            }
            if activeSourceSupportedLayouts.contains(.ukrainian) || activeSourceSupportedLayouts.contains(.russian) {
                if let inferred = inferCyrillicLayout(for: word, allowedLayouts: allowedLayouts),
                   activeSourceSupportedLayouts.contains(inferred) {
                    return inferred
                }
                if activeSourceSupportedLayouts.contains(currentLayout) {
                    return currentLayout
                }
                if activeSourceSupportedLayouts.contains(.ukrainian) {
                    return .ukrainian
                }
                if activeSourceSupportedLayouts.contains(.russian) {
                    return .russian
                }
            }
            return inferCyrillicLayout(for: word, allowedLayouts: allowedLayouts) ?? currentLayout
        case .hebrew:
            return allowedLayouts.contains(.hebrew) ? .hebrew : currentLayout
        case .mixed, .unknown:
            return currentLayout
        }
    }
}
