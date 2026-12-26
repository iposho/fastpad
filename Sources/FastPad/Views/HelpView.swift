import SwiftUI

/// Языки справки. Текст каждого лежит в help.<код>.md.
enum HelpLanguage: String, CaseIterable, Identifiable {
    case en
    case ru

    var id: String { rawValue }

    var name: String {
        switch self {
        case .en: return "English"
        case .ru: return "Русский"
        }
    }

    var windowTitle: String {
        switch self {
        case .en: return "FastPad Help"
        case .ru: return "Справка FastPad"
        }
    }

    /// Первый из языков системы, на котором есть справка; иначе английский.
    static var preferred: HelpLanguage {
        Locale.preferredLanguages.lazy
            .compactMap { HelpLanguage(rawValue: String($0.prefix(2))) }
            .first ?? .en
    }

    var text: String {
        Bundle.main.url(forResource: "help.\(rawValue)", withExtension: "md")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
            ?? "Help file is missing. Build the app with scripts/build.sh."
    }
}

struct HelpView: View {
    @State private var language = HelpLanguage.preferred

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $language) {
                ForEach(HelpLanguage.allCases) { language in
                    Text(language.name).tag(language)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .padding(10)

            Divider()

            MarkdownPreviewView(markdown: language.text, baseFontSize: 13)
                .id(language)
        }
        .onChange(of: language) { newValue in
            NSApp.keyWindow?.title = newValue.windowTitle
        }
    }
}
