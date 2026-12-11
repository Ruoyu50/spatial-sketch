import Foundation
import Combine

enum AppLanguageChoice:String,CaseIterable,Identifiable {
    case system, simplifiedChinese="zh-Hans",english="en"
    var id:String {rawValue}
    var displayName:String {
        switch self {case .system:return L10n.text("跟随系统");case .simplifiedChinese:return "简体中文";case .english:return "English"}
    }
}
enum LanguageResolution {
    static func language(_ choice:AppLanguageChoice,preferred:[String])->String {
        switch choice {
        case .simplifiedChinese:return "zh-Hans"
        case .english:return "en"
        case .system:
            let first=preferred.first?.lowercased() ?? "en"
            if first == "zh" || first.hasPrefix("zh-hans") || first.hasPrefix("zh-cn") || first.hasPrefix("zh-sg") {return "zh-Hans"}
            return "en"
        }
    }
}
final class AppLocalization:ObservableObject {
    static let shared=AppLocalization()
    static let preferenceKey="ARBrush.interfaceLanguage"
    private let defaults:UserDefaults
    @Published var choice:AppLanguageChoice {
        didSet {defaults.set(choice.rawValue,forKey:Self.preferenceKey);refreshSystemLanguage()}
    }
    @Published private(set) var language:String
    init(defaults:UserDefaults = .standard) {
        self.defaults=defaults
        let choice=AppLanguageChoice(rawValue:defaults.string(forKey:Self.preferenceKey) ?? "system") ?? .system
        self.choice=choice;language=LanguageResolution.language(choice,preferred:Locale.preferredLanguages)
    }
    func refreshSystemLanguage() {
        let next=LanguageResolution.language(choice,preferred:Locale.preferredLanguages)
        if next != language {language=next}
    }
}
enum L10n {
    static var locale:Locale {Locale(identifier:AppLocalization.shared.language)}
    static func text(_ key:String)->String {
        let language=AppLocalization.shared.language
        let bundle=Bundle.main.path(forResource:language,ofType:"lproj").flatMap(Bundle.init(path:)) ?? .main
        return bundle.localizedString(forKey:key,value:key,table:"Localizable")
    }
    static func format(_ key:String,_ arguments:CVarArg...)->String {
        String(format:text(key),locale:locale,arguments:arguments)
    }
}
