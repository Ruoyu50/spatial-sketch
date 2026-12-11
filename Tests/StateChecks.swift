import Foundation

@main struct StateChecks {
    static func main() throws {
        precondition(SelectionPolicy.lastValid([0,2],order:[2,0,3],valid:0..<4)==0,"last removed element falls back to most recent still-valid selection")
        precondition(SelectionPolicy.lastValid([],order:[2,0,3],valid:0..<4)==nil)
        precondition(SelectionPolicy.collapse([0,2,3],last:2,valid:0..<4)==[2])
        precondition(SelectionPolicy.collapse([0,2,3],last:7,valid:0..<4).isEmpty)
        precondition(SelectionPolicy.collapse([0,2],last:nil,valid:0..<4).isEmpty)
        precondition(SelectionPolicy.click([0,2,3],index:2,additive:false)==[2],"single click replaces even an old group member")
        precondition(SelectionPolicy.click([0,2,3],index:1,additive:false)==[1])
        precondition(SelectionPolicy.click([0,2],index:1,additive:true)==[0,1,2])
        precondition(SelectionPolicy.click([0,2],index:2,additive:true)==[0])
        precondition(LanguageResolution.language(.system,preferred:["zh-Hans-CN"])=="zh-Hans")
        precondition(LanguageResolution.language(.system,preferred:["zh-CN"])=="zh-Hans")
        precondition(LanguageResolution.language(.system,preferred:["zh"])=="zh-Hans")
        for code in ["fr-FR","zh-Hant-TW","ja-JP","en-GB"] {precondition(LanguageResolution.language(.system,preferred:[code])=="en")}
        precondition(LanguageResolution.language(.english,preferred:["zh-Hans"])=="en")
        precondition(LanguageResolution.language(.simplifiedChinese,preferred:["en"])=="zh-Hans")
        let suite="ARBrush.LocalizationTests.\(UUID().uuidString)",defaults=UserDefaults(suiteName:suite)!
        defer {defaults.removePersistentDomain(forName:suite)} // Only this newly-created test suite.
        let manager=AppLocalization(defaults:defaults)
        precondition(manager.choice == .system)
        manager.choice = .english
        precondition(manager.language == "en","effective language changes immediately")
        precondition(AppLocalization(defaults:defaults).choice == .english)
        manager.choice = .simplifiedChinese
        precondition(manager.language == "zh-Hans","effective language changes immediately")
        precondition(AppLocalization(defaults:defaults).choice == .simplifiedChinese)
        manager.choice = .system
        precondition(AppLocalization(defaults:defaults).choice == .system)
        let url=URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent("ARBrush/Localizable.xcstrings")
        let catalog=try JSONSerialization.jsonObject(with:Data(contentsOf:url)) as! [String:Any]
        let strings=catalog["strings"] as! [String:[String:Any]]
        for (key,entry) in strings {
            let locales=entry["localizations"] as! [String:[String:Any]]
            for language in ["en","zh-Hans"] {
                let unit=locales[language]?["stringUnit"] as? [String:Any]
                precondition(!(unit?["value"] as? String ?? "").isEmpty,"missing \(language) for \(key)")
            }
        }
        print("PASS: last-active single selection, replacement vs additive clicks, system fallback, language preference persistence and bilingual catalog coverage (not lifecycle/touch tests)")
    }
}
