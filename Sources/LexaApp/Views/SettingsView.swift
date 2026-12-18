import SwiftUI

public struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var didClearHistory = false

    public init() {}

    public var body: some View {
        Form {
            Section("Reading & Comprehension") {
                Toggle("Hide Chinese meanings by default", isOn: $model.hideChineseByDefault)
                Text("When enabled, Chinese translations stay hidden until you click to peek or press ⌘H.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("US Pronunciation") {
                HStack {
                    Text("Speech rate")
                    Slider(value: $model.speechRate, in: 0.30...0.65, step: 0.02)
                    Text(String(format: "%.2f", model.speechRate))
                        .font(.system(.caption, design: .monospaced))
                        .frame(width: 36, alignment: .trailing)
                }
                Button("Test US Voice") {
                    model.playWord("serendipity")
                }
                .controlSize(.small)
            }

            Section("Trackpad Force Click Lookup") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Inside Lexa: Force Click any derivative, synonym, or antonym chip to open a quick preview popover.")
                        .font(.caption)
                    Text("Across macOS: Select text in any app and use Services → Look Up in Lexa, or open lexa://lookup?word=hello. To appear directly inside Apple’s system Force Click Look Up panel, export the bundled Lexa.dictionary using scripts/export_dictionary_xml.py with Apple’s Dictionary Development Kit.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("History") {
                HStack {
                    Text("\(model.history.count) recent lookups stored locally")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(didClearHistory ? "Cleared" : "Clear History") {
                        model.clearHistory()
                        didClearHistory = true
                    }
                    .disabled(model.history.isEmpty)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 370)
    }
}
