import Foundation
import SwiftUI

/// The newest build GitHub publishes, and the day this copy stops opening.
/// iOS does not let an app install itself, so an update is a download the owner
/// finishes with his signer; this only tells him and opens the file.
enum UpdateCheck {
    struct Release: Equatable {
        let build: Int
        let tag: String
        let ipa: URL
        let page: URL
    }

    static var current: Int { Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "") ?? 0 }

    /// Where the builds are published.
    static let repo = "ahmedembaby/sawwaq-ios"

    static func newer() async -> Release? {
        guard let url = URL(string: "https://api.github.com/repos/\(repo)/releases/latest") else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        guard let (data, answer) = try? await URLSession.shared.data(for: request),
              (answer as? HTTPURLResponse)?.statusCode == 200,
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let tag = object["tag_name"] as? String,
              let page = (object["html_url"] as? String).flatMap(URL.init(string:)) else { return nil }
        let build = Int(tag.replacingOccurrences(of: "build-", with: "")) ?? 0
        guard build > current else { return nil }
        let assets = object["assets"] as? [[String: Any]] ?? []
        let ipa = assets
            .compactMap { ($0["browser_download_url"] as? String).flatMap(URL.init(string:)) }
            .first { $0.pathExtension.lowercased() == "ipa" }
        return Release(build: build, tag: tag, ipa: ipa ?? page, page: page)
    }
}

/// How long this copy keeps opening. A free Apple ID signs it for seven days,
/// and the profile Sideloadly put in the bundle carries the exact moment.
enum SigningLife {
    static var ends: Date? {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let text = String(data: data, encoding: .isoLatin1),
              let start = text.range(of: "<?xml"),
              let end = text.range(of: "</plist>") else { return nil }
        let plist = String(text[start.lowerBound..<end.upperBound])
        guard let raw = try? PropertyListSerialization.propertyList(from: Data(plist.utf8), format: nil),
              let parsed = raw as? [String: Any],
              let date = parsed["ExpirationDate"] as? Date else { return nil }
        return date
    }

    static var daysLeft: Int? {
        guard let ends else { return nil }
        return Calendar.current.dateComponents([.day], from: Date(), to: ends).day
    }
}

/// The two lines about staying current, in Settings.
struct UpdateRow: View {
    @State private var release: UpdateCheck.Release?

    var body: some View {
        Group {
            if let release {
                Link(destination: release.ipa) {
                    FlightRow(title: "Update available", note: "Build \(release.build). Download it, then install it with your signer.", icon: "arrow.down.circle") {
                        RowArrow(leaves: true)
                    }
                }
                .buttonStyle(RowButton())
                .accessibilityIdentifier("settings.update")
            } else {
                FlightRow(title: "Up to date", note: "Build \(UpdateCheck.current)", icon: "checkmark.seal")
            }
        }
        .task { release = await UpdateCheck.newer() }
    }
}

struct SigningRow: View {
    var body: some View {
        FlightRow(title: "Signing", note: "\(words)", icon: "clock.badge.exclamationmark")
    }

    private var words: String {
        guard let days = SigningLife.daysLeft else { return "Not known yet." }
        if days < 0 { return "Expired. Sign the app again to open it." }
        if days == 0 { return "Ends today. Sign the app again." }
        return "\(days) day\(days == 1 ? "" : "s") left before it needs signing again."
    }
}
