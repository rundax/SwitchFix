import Dictionary

public enum AutomaticDictionaryReadiness {
    @discardableResult
    public static func prepare(_ layout: Layout) -> Bool {
        let language: Language
        switch layout {
        case .english: language = .english
        case .ukrainian: language = .ukrainian
        case .russian: language = .russian
        case .hebrew: language = .hebrew
        }
        return DictionaryLoader.shared.prewarm(language: language)
    }
}
