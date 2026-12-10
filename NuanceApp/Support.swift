import Foundation
import WebKit

/// 本地偏好，键名与 Android 版保持一致
enum Prefs {

    private static let d = UserDefaults.standard

    static var lang: String {
        get { d.string(forKey: "lang") ?? "auto" }
        set { d.set(newValue, forKey: "lang") }
    }

    static var translateWeb: Bool {
        get { d.object(forKey: "translate") == nil ? true : d.bool(forKey: "translate") }
        set { d.set(newValue, forKey: "translate") }
    }

    /// 0 关 / 1 英文 / 2 中文 / 3 双语
    static var captionMode: Int {
        get { d.object(forKey: "caption_mode") == nil ? 1 : d.integer(forKey: "caption_mode") }
        set { d.set(newValue, forKey: "caption_mode") }
    }

    /// 0 小 / 1 中 / 2 大
    static var captionSize: Int {
        get { d.object(forKey: "caption_size") == nil ? 1 : d.integer(forKey: "caption_size") }
        set { d.set(newValue, forKey: "caption_size") }
    }

    /// 0 关 / 1 OpenAI 兼容 / 2 LibreTranslate
    static var transProvider: Int {
        get { d.object(forKey: "trans_provider") == nil ? 0 : d.integer(forKey: "trans_provider") }
        set { d.set(newValue, forKey: "trans_provider") }
    }

    static var transURL: String {
        get { d.string(forKey: "trans_url") ?? "" }
        set { d.set(newValue, forKey: "trans_url") }
    }

    static var transKey: String {
        get { d.string(forKey: "trans_key") ?? "" }
        set { d.set(newValue, forKey: "trans_key") }
    }

    static var transModel: String {
        get { d.string(forKey: "trans_model") ?? "deepseek-chat" }
        set { d.set(newValue, forKey: "trans_model") }
    }

    static var transReady: Bool {
        return transProvider != 0 && transURL.count > 6
    }

    static var isEnglish: Bool {
        switch lang {
        case "en": return true
        case "zh": return false
        default:
            let code = Locale.preferredLanguages.first ?? "en"
            return !code.hasPrefix("zh")
        }
    }
}

/// 简易双语文案
func L(_ zh: String, _ en: String) -> String {
    return Prefs.isEnglish ? en : zh
}

/// 从包里读注入脚本
enum Injector {

    static func asset(_ name: String) -> String {
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        if let url = Bundle.main.url(forResource: base, withExtension: ext),
           let text = try? String(contentsOf: url, encoding: .utf8) {
            return text
        }
        return name.hasSuffix(".json") ? "{}" : ""
    }

    /// 文档开始时就注入配置与脚本，早于页面自己的 JS
    static func userScript() -> WKUserScript? {
        let translate = Prefs.translateWeb && !Prefs.isEnglish
        let dictJSON = translate ? asset("i18n.json") : "{}"
        let config = "window.__NZ__={translate:\(translate),captionMode:\(Prefs.captionMode),dict:\(dictJSON)};"
        let code = config + "\n" + asset("inject.js")
        return WKUserScript(source: code, injectionTime: .atDocumentStart, forMainFrameOnly: true)
    }
}

/// 英译中，支持 OpenAI 兼容接口与 LibreTranslate
final class Translator {

    static let shared = Translator()
    private var cache: [String: String] = [:]
    private let queue = DispatchQueue(label: "nuance.translate")

    func needsTranslation(_ text: String) -> Bool {
        if text.isEmpty { return false }
        // 已经是中文就不再翻译
        for scalar in text.unicodeScalars where (0x4E00...0x9FFF).contains(scalar.value) {
            return false
        }
        return text.unicodeScalars.contains { $0.value < 128 && CharacterSet.letters.contains($0) }
    }

    func translate(_ text: String, completion: @escaping (String?) -> Void) {
        guard Prefs.transReady, needsTranslation(text) else {
            completion(nil)
            return
        }
        let key = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let hit = cache[key] {
            completion(hit)
            return
        }
        queue.async {
            let result = Prefs.transProvider == 1 ? self.viaOpenAI(key) : self.viaLibre(key)
            DispatchQueue.main.async {
                if let r = result, !r.isEmpty {
                    self.cache[key] = r
                    completion(r)
                } else {
                    completion(nil)
                }
            }
        }
    }

    private func post(_ urlString: String, body: [String: Any], apiKey: String?) -> Any? {
        guard let url = URL(string: urlString) else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 15
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let k = apiKey, !k.isEmpty {
            req.setValue("Bearer \(k)", forHTTPHeaderField: "Authorization")
        }
        req.httpBody = try? JSONSerialization.data(withJSONObject: body, options: [])
        let sem = DispatchSemaphore(value: 0)
        var payload: Any?
        URLSession.shared.dataTask(with: req) { data, _, _ in
            if let data = data {
                payload = try? JSONSerialization.jsonObject(with: data, options: [])
            }
            sem.signal()
        }.resume()
        _ = sem.wait(timeout: .now() + 20)
        return payload
    }

    private func viaOpenAI(_ text: String) -> String? {
        var base = Prefs.transURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if base.hasSuffix("/") { base.removeLast() }
        if !base.contains("/chat/completions") { base += "/chat/completions" }
        let body: [String: Any] = [
            "model": Prefs.transModel,
            "temperature": 0,
            "max_tokens": 300,
            "messages": [
                ["role": "system",
                 "content": "You translate English conversation subtitles into natural Simplified Chinese. Reply with the translation only."],
                ["role": "user", "content": text]
            ]
        ]
        guard let json = post(base, body: body, apiKey: Prefs.transKey) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String else { return nil }
        return content.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func viaLibre(_ text: String) -> String? {
        var body: [String: Any] = ["q": text, "source": "en", "target": "zh", "format": "text"]
        if !Prefs.transKey.isEmpty { body["api_key"] = Prefs.transKey }
        guard let json = post(Prefs.transURL, body: body, apiKey: nil) as? [String: Any],
              let out = json["translatedText"] as? String else { return nil }
        return out
    }
}