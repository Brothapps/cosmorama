import Foundation

/// A text in the language of the Mac. The Catalan in the code is the key; the rest are in Resources/*.lproj, and tools/strings.py checks that none is missing.
/// `Text("…")`, `Button("…")` and the like already do this on their own.
func L(_ key: String.LocalizationValue) -> String { String(localized: key) }
/// Dates and numbers are written in the same language as the texts.
let tongue = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")
/// Whole sentences, one after the other. Japanese leaves no space between them.
func sentences(_ s: String...) -> String { s.filter { !$0.isEmpty }.joined(separator: tongue.language.languageCode == .japanese ? "" : " ") }
func gb(_ g: Double, _ decimals: Int) -> String { L("\(String(format: "%.\(decimals)f", locale: tongue, g)) GB") }
