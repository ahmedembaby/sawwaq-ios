import Foundation

/// Arabic for the words the owner sees. Every key is the English the app was
/// written in, so a line without a translation stays in English instead of
/// disappearing. `Text` and `LocalizedStringKey` reach the same table on their
/// own; this is for the strings that are handed around as plain `String`.
func ar(_ english: String) -> String {
    NSLocalizedString(english, tableName: nil, bundle: .main, value: english, comment: "")
}
