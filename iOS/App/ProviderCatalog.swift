import Foundation

/// One model as its provider describes it, and as we have tried it ourselves.
struct CatalogModel: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    /// No charge on this provider's free allowance.
    let free: Bool
    /// Sees a picture of the screen. Nil when nobody has said: the provider's
    /// own catalogue is silent and we have not tried it ourselves.
    var sees: Bool?
    /// Chooses a step, with tools. Nil when nobody has said.
    var tools: Bool?
    /// The day we tried it ourselves. A mark is a claim, and this is its date.
    var checked: String?

    /// One model that does the whole job: looks at the screen and picks the step.
    var fits: Bool { sees == true && tools == true }
    /// Good for the looking, not for the deciding.
    var looksOnly: Bool { sees == true && tools == false }
    /// Good for the deciding, not for the looking.
    var decidesOnly: Bool { sees == false && tools == true }
}

/// Where a provider's own list of models comes from, and what it does and does
/// not say about them.
enum ProviderCatalog {
    /// What we have tried with our own key, and the day we did. OpenRouter and
    /// Kilo publish enough to filter without this; Groq and Gemini publish ids
    /// only, so there a mark is the only thing that knows a model can see.
    static let checked: [String: (sees: Bool, tools: Bool, day: String)] = [
        "particle-ai/particle-1:free": (true, true, "2 Jan 2027"),
        "gemini-3.1-flash-lite": (true, true, "2 Jan 2027"),
        "kilo-auto/free": (false, false, "2 Jan 2027"),
    ]

    struct Trouble: Error {
        let status: Int
        let note: String
    }

    static func list(_ provider: Provider, key: String) async throws -> [CatalogModel] {
        switch provider {
        case .openrouter: return try await openrouter()
        case .kilo: return try await kilo(key)
        case .groq: return try await groq(key)
        case .gemini: return try await gemini(key)
        }
    }

    /// Everything the app needs is in the catalogue: image in, tools, and price.
    private static func openrouter() async throws -> [CatalogModel] {
        let all = try await get(URL(string: "https://openrouter.ai/api/v1/models")!, key: "", bearer: false)
        return entries(all, prefix: "models").compactMap { entry in
            guard let id = entry["id"] as? String, id.hasSuffix(":free") || isFree(entry),
                  let shape = entry["architecture"] as? [String: Any],
                  (shape["input_modalities"] as? [String])?.contains("image") == true,
                  (entry["supported_parameters"] as? [String])?.contains("tools") == true else { return nil }
            return mark(CatalogModel(id: id, name: entry["name"] as? String ?? id, free: true, sees: true, tools: true))
        }
    }

    /// Kilo's gateway speaks OpenRouter's shape, so the same reading works.
    private static func kilo(_ key: String) async throws -> [CatalogModel] {
        let all = try await get(URL(string: "https://api.kilo.ai/api/gateway/models")!, key: key, bearer: true)
        return entries(all, prefix: "models").compactMap { entry in
            guard let id = entry["id"] as? String, (entry["isFree"] as? Bool == true) || isFree(entry) else { return nil }
            let shape = entry["architecture"] as? [String: Any]
            return mark(CatalogModel(id: id, name: entry["name"] as? String ?? id, free: true,
                                     sees: (shape?["input_modalities"] as? [String])?.contains("image"),
                                     tools: (entry["supported_parameters"] as? [String])?.contains("tools")))
        }
    }

    /// Groq lists ids and a window. It does not say which model takes a picture,
    /// so only the ones we have tried are marked.
    private static func groq(_ key: String) async throws -> [CatalogModel] {
        let all = try await get(URL(string: "https://api.groq.com/openai/v1/models")!, key: key, bearer: true)
        return entries(all, prefix: "data").compactMap { entry in
            guard let id = entry["id"] as? String else { return nil }
            let quiet = ["whisper", "tts", "guard", "embed", "playai", "prompt-guard"]
            guard !quiet.contains(where: { id.lowercased().contains($0) }) else { return nil }
            return mark(CatalogModel(id: id, name: id, free: true))
        }
    }

    /// Gemini lists what each model can be asked to do, not what it can see.
    private static func gemini(_ key: String) async throws -> [CatalogModel] {
        let all = try await get(URL(string: "https://generativelanguage.googleapis.com/v1beta/models")!, key: key, bearer: false, header: "x-goog-api-key")
        return entries(all, prefix: "models").compactMap { entry in
            guard let full = entry["name"] as? String, full.hasPrefix("models/gemini"),
                  (entry["supportedGenerationMethods"] as? [String])?.contains("generateContent") == true else { return nil }
            let id = String(full.dropFirst("models/".count))
            return mark(CatalogModel(id: id, name: entry["displayName"] as? String ?? id, free: true))
        }
    }

    // MARK: Reading

    private static func entries(_ data: Data, prefix: String) -> [[String: Any]] {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        if let list = object[prefix] as? [[String: Any]] { return list }
        return object["data"] as? [[String: Any]] ?? []
    }

    private static func isFree(_ entry: [String: Any]) -> Bool {
        guard let price = entry["pricing"] as? [String: Any] else { return false }
        func zero(_ key: String) -> Bool { (Double(price[key] as? String ?? "") ?? 1) == 0 }
        return zero("prompt") && zero("completion")
    }

    /// Our own mark, where we have one, so a row can say what we saw and when.
    private static func mark(_ model: CatalogModel) -> CatalogModel {
        guard let known = checked[model.id] else { return model }
        var model = model
        model.sees = known.sees
        model.tools = known.tools
        model.checked = known.day
        return model
    }

    private static func get(_ url: URL, key: String, bearer: Bool, header: String? = nil) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 20)
        if !key.isEmpty {
            if let header { request.setValue(key, forHTTPHeaderField: header) }
            else if bearer { request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization") }
        }
        let (data, response) = try await URLSession(configuration: .ephemeral).data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            throw Trouble(status: status, note: String(decoding: data.prefix(400), as: UTF8.self))
        }
        return data
    }
}
