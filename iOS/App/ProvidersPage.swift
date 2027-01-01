import SwiftUI
import UIKit

/// Where he picks what runs the steps, and puts his own keys in. The first
/// provider in the list is the one that starts; the rest answer when it can't.
struct ProvidersPage: View {
    @State private var chain = ProviderChain.stored
    @State private var said: [String: String] = [:]

    var body: some View {
        ChoicePage(title: "Providers") {
            FlightSection(footer: "كل مزوّد بمفتاحه، والمفتاح بيتخزن مشفر على الآيفون ومش بيظهر تاني. أول واحد في القايمة هو اللي بيبدأ، والباقي بيشتغل لو وقف.") {
                ForEach(chain.order) { provider in
                    row(provider)
                }
            }
            FlightSection(footer: "المجاني على المزوّد ده غالباً بيتحسب باللي بتبعته، والتطبيق ده بيبعت صورة الشاشة. خلي الشغل الحساس على ChatGPT.") {
                FlightRow(title: "إيه اللي بيوصل للمزوّد", note: "صورة الشاشة، واللي بتقوله، والخطوات.", icon: "eye")
            }
        }
        .onChange(of: chain) { _, next in ProviderChain.stored = next }
    }

    @ViewBuilder private func row(_ provider: Provider) -> some View {
        let state = said[provider.rawValue] ?? standing(provider)
        Button { pick(provider) } label: {
            FlightRow(title: "\(provider.title)", note: "\(state)", icon: "key") {
                RowArrow(value: chain.first == provider ? "الأول" : nil)
            }
        }
        .buttonStyle(RowButton())
    }

    private func standing(_ provider: Provider) -> String {
        if !provider.needsKey { return "من غير مفتاح خالص" }
        return ProviderKeys.saved(provider) ? "المفتاح متخزن" : "دوس عشان تحط المفتاح اللي في الكليبورد"
    }

    private func pick(_ provider: Provider) {
        guard provider.needsKey else {
            chain.prefer(provider)
            said[provider.rawValue] = "بقى الأول، ومش محتاج مفتاح"
            return
        }
        if let saved = ProviderKeys.read(provider), ProviderKeys.saved(provider), said[provider.rawValue] == nil {
            // Already has a key: this tap is about the order, not the key.
            chain.prefer(provider)
            said[provider.rawValue] = "بقى الأول"
            return
        }
        guard let key = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else {
            said[provider.rawValue] = "انسخ المفتاح الأول، وبعدين دوس هنا"
            return
        }
        do {
            try ProviderKeys.write(provider, key)
            chain.prefer(provider)
            said[provider.rawValue] = "المفتاح اتخزن، والمزوّد ده بقى الأول"
        } catch {
            said[provider.rawValue] = error.localizedDescription
        }
    }
}
