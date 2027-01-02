import SwiftUI

/// Who runs the phone, and the choices that change how. Everything applies from
/// the next call.
struct YourAIPage: View {
    let brain: Brain
    let use: (Brain) -> Void
    @State private var setup = RouterSetup.saved

    var body: some View {
        ChoicePage(title: "Your AI") {
            FlightSection(footer: brain == .skydive ? "OpenAI hears you and sees your screen." : nil, inset: 18) {
                Pick(title: "esm3ni", note: "With your ChatGPT plan", chosen: brain == .skydive) { use(.skydive) }.accessibilityIdentifier("ai.skydive")
                if PhoneMind.shared.present {
                    Pick(title: "Local", note: "On this iPhone. Free and private, experimental", chosen: brain == .phone) { use(.phone) }.accessibilityIdentifier("ai.phone")
                }
                Pick(title: "Your provider", note: "Kilo, OpenRouter, Groq or Gemini, with your own key", chosen: brain == .mix) { use(.mix) }.accessibilityIdentifier("ai.mix")
            }
            FlightSection(footer: "The provider you choose is the only one asked. Its own free models are listed under Sees and taps.") {
                NavigationLink { ProvidersPage() } label: {
                    FlightRow(title: "Providers", note: "Kilo, OpenRouter, Groq and Gemini, with your own keys", icon: "key") {
                        RowArrow(value: "\(ProviderChain.stored.chosen.title)")
                    }
                }
                .buttonStyle(RowButton()).accessibilityIdentifier("ai.providers")
            }
            if brain == .mix { MixSections(setup: $setup) }
            if brain == .phone { MindSections() }
        }
        .onChange(of: setup) { _, next in RouterSetup.saved = next }
    }
}

private struct MixSections: View {
    @Binding var setup: RouterSetup
    @State private var credit: Double?
    @State private var last = RouterTally.last

    var body: some View {
        if ProviderChain.stored.chosen == .openrouter {
            FlightSection(footer: footer) { Tradeoff(setup: $setup).padding(18) }
        }
        FlightSection {
            NavigationLink { HandsPage(setup: $setup) } label: {
                FlightRow(title: "Sees and taps", icon: "hand.tap") { RowArrow(value: "\(setup.hands.name)") }
            }
            .buttonStyle(RowButton()).accessibilityIdentifier("ai.hands")
            NavigationLink { EarsPage(ears: $setup.ears) } label: {
                FlightRow(title: "Hears you", icon: "ear") { RowArrow(value: "\(setup.ears.name)") }
            }
            .buttonStyle(RowButton()).accessibilityIdentifier("ai.ears")
            NavigationLink { AdvancedPage(setup: $setup) } label: {
                FlightRow(title: "Advanced", icon: "slider.horizontal.3") { RowArrow(value: setup.changes == 0 ? nil : "\(setup.changes) changed") }
            }
            .buttonStyle(RowButton()).accessibilityIdentifier("ai.advanced")
        }
        FlightSection(footer: "ElevenLabs hears you. \(setup.hands.maker) sees your screen.") {
            if let last {
                FlightRow(title: "Last call", note: "\(words(last))", icon: "clock")
            }
            Link(destination: URL(string: "https://openrouter.ai/activity")!) {
                FlightRow(title: "OpenRouter credit", icon: "creditcard") {
                    HStack(spacing: 6) {
                        if let credit { Text(credit, format: .currency(code: "USD")).foregroundStyle(FlightPalette.detail).monospacedDigit() }
                        RowArrow(leaves: true)
                    }
                }
            }
            .buttonStyle(RowButton())
        }
        .task { credit = await RouterCatalog.credit() }
    }
    private var footer: LocalizedStringKey? {
        if setup.hands.passed == nil { return "Not tested by us." }
        return setup.tuning.changes > 0 ? "Tested without your own settings." : nil
    }
    /// What the choices above did for its owner, in numbers only.
    private func words(_ tally: RouterTally) -> String {
        ["\(tally.requests) \(tally.requests == 1 ? "request" : "requests")", tally.each.map { ModelPrice.seconds($0) + " a step" }, ModelPrice.words(tally.dollars * 100)]
            .compactMap { $0 }.joined(separator: " · ")
    }
}

/// The three tested places between fast and careful, and what each one means.
private struct Tradeoff: View {
    @Binding var setup: RouterSetup
    private var place: Binding<Double> {
        Binding(get: { Double((setup.preset ?? .balanced).rawValue) }, set: { value in
            guard let preset = RouterSetup.Preset(rawValue: Int(value.rounded())), preset != setup.preset else { return }
            setup.hands = preset.model
        })
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(.title3.weight(.semibold)).tracking(-0.4)
            VStack(spacing: 6) {
                Slider(value: place, in: 0...2, step: 1) { Text("Speed or accuracy") } minimumValueLabel: {
                    Image(systemName: "hare.fill")
                } maximumValueLabel: {
                    Image(systemName: "scope")
                }
                .tint(FlightPalette.ink).opacity(setup.preset == nil ? 0.45 : 1).accessibilityIdentifier("ai.tradeoff")
                .accessibilityValue(Text(title))
                HStack { Text("Faster"); Spacer(); Text("More accurate") }.font(.caption).foregroundStyle(FlightPalette.detail)
            }
            if setup.hands.passed != nil {
                HStack(alignment: .top, spacing: 10) {
                    Fact(value: setup.hands.pace.map(ModelPrice.seconds), label: "a step")
                    Fact(value: setup.hands.passed.map { "\($0) of \(RouterModel.trials)" }, label: "tests passed")
                    Fact(value: setup.hands.each.map(ModelPrice.words), label: "a request")
                }
            }
        }
    }
    private var title: LocalizedStringKey {
        switch setup.preset {
        case .fastest: "Fastest"
        case .balanced: "Balanced"
        case .careful: "Most careful"
        case nil: "Your own pick"
        }
    }
}
private struct Fact: View {
    let value: String?
    let label: LocalizedStringKey
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value ?? "–").font(.headline).monospacedDigit().contentTransition(.numericText())
            Text(label).font(.caption).foregroundStyle(FlightPalette.detail).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
}
enum ModelPrice {
    static func words(_ cents: Double) -> String {
        cents < 1 ? "under 1¢" : cents < 100 ? "\(Int(cents.rounded()))¢" : (cents / 100).formatted(.currency(code: "USD"))
    }
    static func seconds(_ value: Double) -> String { "\(value.formatted(.number.precision(.fractionLength(1)))) s" }
}
private extension RouterModel {
    var each: Double? { cents.map { $0 / 10 } }
}

private struct EarsPage: View {
    @Binding var ears: RouterSetup.Ears
    var body: some View {
        ChoicePage(title: "Hears you") {
            FlightSection(footer: "Both understand many languages.", inset: 18) {
                ForEach(RouterSetup.Ears.allCases) { option in
                    Pick(title: "\(option.name)", note: option.foresees ? "Can tell when you’re about to finish" : "Waits until you’ve finished",
                        chosen: option == ears) { ears = option }
                }
            }
        }
    }
}

private struct HandsPage: View {
    @Binding var setup: RouterSetup
    @State private var chain = ProviderChain.stored
    @State private var list = [CatalogModel]()
    @State private var loading = false
    @State private var why: String?
    @State private var two = false

    private var provider: Provider { chain.chosen }
    /// Models that can be shown the screen, as far as anyone knows.
    private var seeing: [CatalogModel] { list.filter { $0.sees != false } }
    /// Models that can choose a step. With one model doing both, it has to see too.
    private var choosing: [CatalogModel] { list.filter { $0.tools != false && (two || $0.sees != false) } }

    var body: some View {
        ChoicePage(title: "Sees and taps") {
            FlightSection(title: "One model or two", footer: "Two models cost two requests a step, so a free allowance covers about half as many steps.", inset: 18) {
                Pick(title: "One model", note: "Looks at the screen and chooses the step. One request a step.", chosen: !two) {
                    two = false
                    var chain = ProviderChain.stored
                    chain.looker = nil
                    ProviderChain.stored = chain
                    self.chain = chain
                }
                Pick(title: "Two models", note: "One reads the screen, the other chooses the step. Two requests a step.", chosen: two) { two = true }
            }
            if two {
                FlightSection(title: "Reads the screen", footer: "It describes the screen. It never chooses a step.", inset: 18) {
                    rows(seeing, looking: true)
                }
            }
            FlightSection(title: "Chooses the step", footer: two ? "It gets the description, not the picture." : nil, inset: 18) {
                rows(choosing, looking: false)
            }
        }
        .task { await load() }
    }

    @ViewBuilder private func rows(_ models: [CatalogModel], looking: Bool) -> some View {
        if let why, models.isEmpty {
            Text(why).font(.subheadline).foregroundStyle(FlightPalette.detail).padding(18).frame(maxWidth: .infinity, alignment: .leading)
        } else if models.isEmpty {
            Text(loading ? "Loading…" : "Nothing here fits.").font(.subheadline).foregroundStyle(FlightPalette.detail).padding(18).frame(maxWidth: .infinity, alignment: .leading)
        } else {
            ForEach(models) { model in row(model, looking: looking) }
        }
    }

    private func row(_ model: CatalogModel, looking: Bool) -> some View {
        let chosen = looking ? chain.looker == model.id : model.id == setup.hands.id
        return Pick(title: "\(model.name)", note: "\(facts(model))", chosen: chosen) {
            var chain = ProviderChain.stored
            if looking {
                chain.looker = model.id
            } else {
                setup.hands = RouterModel.named(model.id)
                chain.models[provider.rawValue] = model.id
                if !two { chain.looker = nil }
            }
            ProviderChain.stored = chain
            self.chain = chain
        }
    }

    /// What we can honestly say about a model, in the row itself.
    private func facts(_ model: CatalogModel) -> String {
        var parts = [String]()
        if let day = model.checked { parts.append(String(format: ar("Verified by us %@"), day)) }
        else if model.sees == nil || model.tools == nil { parts.append(ar("Not checked yet")) }
        if model.fits { parts.append(ar("Does both")) }
        if model.looksOnly { parts.append(ar("Reads the screen only")) }
        if model.decidesOnly { parts.append(ar("Chooses the step only")) }
        parts.append(model.free ? ar("Free") : ar("Paid"))
        return parts.joined(separator: " · ")
    }

    private func load() async {
        guard list.isEmpty, !loading else { return }
        loading = true
        do {
            let found = try await ProviderCatalog.list(provider, key: ProviderKeys.read(provider) ?? "")
            list = found
            why = found.isEmpty ? ar("This provider lists no free model right now.") : nil
        } catch {
            why = message(error)
        }
        loading = false
    }

    /// Why the list is not here, in words he can act on.
    private func message(_ error: Error) -> String {
        guard let trouble = error as? ProviderCatalog.Trouble else { return ar("Couldn’t reach the provider. Check your connection.") }
        switch trouble.status {
        case 401: return String(format: ar("%@ didn’t accept the saved key. Add it again in Settings, Your AI."), provider.title)
        case 429: return String(format: ar("%@ has used up its %@."), provider.title, ar("daily allowance"))
        default: return String(format: ar("%@ answered %@."), provider.title, "\(trouble.status)")
        }
    }
}

private struct Pick: View {
    let title: LocalizedStringKey
    let note: LocalizedStringKey
    let chosen: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.body)
                    Text(note).font(.footnote).foregroundStyle(FlightPalette.detail)
                }
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                if chosen { Image(systemName: "checkmark").font(.body.weight(.semibold)) }
            }
            .padding(.horizontal, 18).padding(.vertical, 13).contentShape(Rectangle())
        }
        .buttonStyle(RowButton()).accessibilityAddTraits(chosen ? .isSelected : [])
    }
}
