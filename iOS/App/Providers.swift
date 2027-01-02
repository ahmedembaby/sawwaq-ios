import Foundation
import Security

/// A place a model can come from. All four speak the same OpenAI-compatible
/// chat-completions API, so only the address, the key and the model name change
/// between them, and one request builder serves them all.
enum Provider: String, Codable, CaseIterable, Identifiable, Sendable {
    case kilo, openrouter, groq, gemini

    var id: String { rawValue }

    var title: String {
        switch self {
        case .kilo: "Kilo"
        case .openrouter: "OpenRouter"
        case .groq: "Groq"
        case .gemini: "Gemini"
        }
    }

    /// Where its chat completions live. Gemini offers the same shape as the
    /// others under /v1beta/openai, so it needs no separate client.
    var endpoint: URL {
        switch self {
        case .kilo: URL(string: "https://api.kilo.ai/api/gateway/chat/completions")!
        case .openrouter: URL(string: "https://openrouter.ai/api/v1/chat/completions")!
        case .groq: URL(string: "https://api.groq.com/openai/v1/chat/completions")!
        case .gemini: URL(string: "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions")!
        }
    }

    /// Kilo's gateway answers without a key for its free models. The others
    /// need the owner's own key before anything is sent.
    var needsKey: Bool { self != .kilo }

    /// What a key from here starts with, to catch a key pasted in the wrong box.
    var keyPrefix: String? {
        switch self {
        case .kilo: nil
        case .openrouter: "sk-or-"
        case .groq: "gsk_"
        case .gemini: "AIza"
        }
    }

    /// Models known to be free here. OpenRouter's list is long and changes, so
    /// the app asks it for the list and the owner picks; the rest are fixed.
    var models: [String] {
        switch self {
        // Checked against the live gateway on 2 January 2027 with a real token:
        // Nemotron 3.5 Super answers 503, kilo-auto answers 200 for words but 404
        // for a picture. Particle reads the screen and calls tools.
        case .kilo: ["particle-ai/particle-1:free", "kilo-auto/free"]
        // A router over OpenRouter's free models, so the default costs nothing and
        // survives one of them being out. See and taps can pick a named one.
        case .openrouter: ["openrouter/free"]
        // Groq retired its Llama 4 models: Scout on 17 July 2026, Maverick on
        // 9 March 2026. Qwen 3.8 27B is its multimodal model with tool use.
        case .groq: ["qwen/qwen3.8-27b"]
        case .gemini: ["gemini-3.5-flash", "gemini-3.1-flash-lite"]
        }
    }

    var defaultModel: String { models.first ?? "" }

    /// Whether a model can be shown a picture of the screen. Only the ones measured
    /// to refuse them are named here, so a model typed in by hand is still tried and
    /// a provider that says no moves the call on like any other refusal.
    func sees(_ model: String) -> Bool {
        let id = model.trimmingCharacters(in: .whitespacesAndNewlines)
        switch (self, id) {
        case (.kilo, "kilo-auto/free"): return false
        default: return true
        }
    }

    /// Said where he picks a provider, not in a footnote. Free tiers are what
    /// pays for the service, so what he says and what is on screen may be kept.
    var logging: String {
        "A free tier usually counts what you send against it. Read the provider's privacy page before you use it on anything private."
    }
}

/// The keys he typed, one per provider, each in this phone's Keychain and never
/// anywhere else. Kilo needs none.
enum ProviderKeys {
    private static func query(_ provider: Provider) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "Sawwaq") + ".provider." + provider.rawValue,
         kSecAttrAccount as String: "key"]
    }

    static func read(_ provider: Provider) -> String? {
        // Kilo answers without a token, and answers more with one.
        var q = query(provider)
        q[kSecReturnData as String] = true
        var item: CFTypeRef?
        if SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let data = item as? Data,
           let key = String(data: data, encoding: .utf8) {
            return key
        }
        // An OpenRouter key saved by an earlier build lives in its own entry.
        return provider == .openrouter ? RouterVault.read() : nil
    }

    static func write(_ provider: Provider, _ key: String) throws {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw ProviderTrouble.emptyKey }
        if let prefix = provider.keyPrefix, !key.hasPrefix(prefix) { throw ProviderTrouble.wrongKey(provider) }
        guard key.utf8.count < 400 else { throw ProviderTrouble.wrongKey(provider) }
        let fields: [String: Any] = [kSecValueData as String: Data(key.utf8),
                                     kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        var status = SecItemUpdate(query(provider) as CFDictionary, fields as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query(provider).merging(fields) { _, new in new } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw ProviderTrouble.lockedKey }
    }

    static func clear(_ provider: Provider) throws {
        let status = SecItemDelete(query(provider) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw ProviderTrouble.lockedKey }
    }

    static func saved(_ provider: Provider) -> Bool { !provider.needsKey || read(provider) != nil }
}

enum ProviderTrouble: LocalizedError {
    case emptyKey, wrongKey(Provider), lockedKey, noProvider

    var errorDescription: String? {
        switch self {
        case .emptyKey: "اكتب المفتاح الأول."
        case .wrongKey(let provider): "المفتاح ده مش بتاع \(provider.title)."
        case .lockedKey: "افتح قفل الآيفون وحاول تحفظ المفتاح تاني."
        case .noProvider: "مفيش مزوّد جاهز. ضيف مفتاح لواحد الأول."
        }
    }
}

/// The order he wants them tried in, and the model he picked for each. The
/// first one that answers does the step; the rest are the fallback.
struct ProviderChain: Codable, Equatable, Sendable {
    /// In the order their free allowances last longest: Groq's hundred a day,
    /// then OpenRouter's fifty, then Gemini's twenty. Kilo last, because needing
    /// no key is not evidence that a provider answers.
    var order: [Provider] = [.groq, .openrouter, .gemini, .kilo]
    var models: [String: String] = [:]
    /// The provider that last chose a step here. A call starts with it.
    var lastGood: Provider?
    /// Providers that answered 429 or 503, and the second they can be asked again.
    var cooling: [String: Double]?
    /// Which arrangement this is. Nil means the one written before he asked for
    /// the order below, and it is set once.
    var version: Int?

    func model(_ provider: Provider) -> String {
        let chosen = models[provider.rawValue]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return chosen.isEmpty ? provider.defaultModel : chosen
    }

    /// The one provider he chose. There is no second: a call this one cannot
    /// finish ends, and says why.
    var chosen: Provider { order.first ?? .groq }

    /// Ready to answer: a key where one is needed, and a model.
    var ready: [Provider] {
        [chosen].filter { ProviderKeys.saved($0) && !model($0).isEmpty }
    }

    /// Remembers that this provider asked to be left alone for a while.
    mutating func cool(_ provider: Provider, for seconds: Double) {
        var cooling = cooling ?? [:]
        cooling[provider.rawValue] = Date().timeIntervalSince1970 + seconds
        self.cooling = cooling
    }

    /// Remembers that this provider did the work, so the next call starts with it.
    mutating func worked(_ provider: Provider) {
        lastGood = provider
        var cooling = cooling ?? [:]
        cooling[provider.rawValue] = nil
        self.cooling = cooling
    }

    var first: Provider? { ready.first }

    /// The model he picked to read the screen for the one that cannot see it.
    /// Empty or missing means one model does both, which is the cheaper case.
    var eyes: [String: String]?
    var looker: String? {
        get { eyes?[chosen.rawValue].flatMap { $0.isEmpty ? nil : $0 } }
        set {
            var eyes = self.eyes ?? [:]
            eyes[chosen.rawValue] = (newValue?.isEmpty == false) ? newValue : nil
            self.eyes = eyes
        }
    }

    /// Moves a provider to the front, keeping the rest of his order.
    mutating func prefer(_ provider: Provider) {
        order.removeAll { $0 == provider }
        order.insert(provider, at: 0)
    }
}

extension ProviderChain {
    private static let where_ = "sawwaq.provider.chain"

    /// What he set, kept between launches. An earlier build had no chain, so
    /// the default order is the one it starts from.
    static var stored: ProviderChain {
        get {
            guard let data = UserDefaults.standard.data(forKey: where_),
                  var chain = try? JSONDecoder().decode(ProviderChain.self, from: data) else { return ProviderChain() }
            if chain.version == nil {
                // He asked for the order that carries furthest on free allowances.
                // This is that request, applied once; from here on his taps stand.
                chain.order = ProviderChain().order
                chain.version = 1
                if let data = try? JSONEncoder().encode(chain) { UserDefaults.standard.set(data, forKey: where_) }
            }
            return chain
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) { UserDefaults.standard.set(data, forKey: where_) }
        }
    }
}
