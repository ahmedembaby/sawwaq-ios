import SwiftUI
import UIKit

/// Where he picks what runs the steps, and puts his own keys in. The first
/// provider in the list is the one that starts; the rest answer when it can't.
struct ProvidersPage: View {
    @State private var chain = ProviderChain.stored
    @State private var said: [String: String] = [:]

    var body: some View {
        ChoicePage(title: "Providers") {
            FlightSection(footer: "Each provider has its own key, kept encrypted on this iPhone and never shown again. The first in the list starts; the rest answer when it cannot.") {
                ForEach(chain.order) { provider in
                    row(provider)
                }
            }
            FlightSection(footer: "A free tier usually counts what you send against it, and this app sends a picture of your screen. Keep sensitive work on ChatGPT.") {
                FlightRow(title: "What reaches the provider", note: "A picture of the screen, what you say, and the steps.", icon: "eye")
            }
        }
        .onChange(of: chain) { _, next in ProviderChain.stored = next }
    }

    @ViewBuilder private func row(_ provider: Provider) -> some View {
        let state = said[provider.rawValue] ?? standing(provider)
        Button { pick(provider) } label: {
            // The status is a plain String, so it has to reach the Arabic table by hand.
            FlightRow(title: "\(provider.title)", note: LocalizedStringKey(ar(state)), icon: "key") {
                RowArrow(value: chain.first == provider ? "First" : nil)
            }
        }
        .buttonStyle(RowButton())
    }

    private func standing(_ provider: Provider) -> String {
        if !provider.needsKey {
            return ProviderKeys.read(provider) == nil ? "No key needed. Tap to paste a token" : "Token saved"
        }
        return ProviderKeys.saved(provider) ? "Key saved" : "Tap to paste the key from your clipboard"
    }

    private func pick(_ provider: Provider) {
        if !provider.needsKey {
            // A token is optional here: pasted, it is used; left alone, the keyless
            // free models still answer.
            let pasted = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if pasted.count >= 20, pasted.count < 400, !pasted.contains(where: \.isWhitespace) {
                do {
                    try ProviderKeys.write(provider, pasted)
                    chain.prefer(provider)
                    said[provider.rawValue] = "Token saved, and it is first"
                } catch {
                    said[provider.rawValue] = error.localizedDescription
                }
            } else {
                chain.prefer(provider)
                said[provider.rawValue] = ProviderKeys.read(provider) == nil ? "It is first now, and needs no key" : "It is first now"
            }
            return
        }
        if let saved = ProviderKeys.read(provider), ProviderKeys.saved(provider), said[provider.rawValue] == nil {
            // Already has a key: this tap is about the order, not the key.
            chain.prefer(provider)
            said[provider.rawValue] = "It is first now"
            return
        }
        guard let key = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else {
            said[provider.rawValue] = "Copy the key first, then tap here"
            return
        }
        do {
            try ProviderKeys.write(provider, key)
            chain.prefer(provider)
            said[provider.rawValue] = "Key saved, and this provider is first"
        } catch {
            said[provider.rawValue] = error.localizedDescription
        }
    }
}
