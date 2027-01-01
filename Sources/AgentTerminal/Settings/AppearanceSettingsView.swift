import AgentCore
import SwiftUI
import UniformTypeIdentifiers

/// Everything about the look. Each change shows at once, so there is nothing to apply.
struct AppearanceSettingsView: View {
    @ObservedObject var settings: SettingsStore
    @State private var fonts: [TerminalFont.Choice] = []
    @State private var choosesImage = false
    @State private var asksReset = false

    private var shown: AppSettings { settings.settings }

    var body: some View {
        Form {
            ThemeSettingsSection(settings: settings)
            textSection
            cursorSection
            backgroundSection
            windowSection
            Button("Reset Appearance…") { asksReset = true }
                .confirmationDialog("Reset the appearance?", isPresented: $asksReset) {
                    Button("Reset", role: .destructive) { settings.update { $0.resetAppearance() } }
                } message: {
                    Text("Everything on this page goes back to how it was at first. Your own themes and your shortcuts stay.")
                }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .task { if fonts.isEmpty { fonts = await TerminalFont.choices() } }
        .fileImporter(isPresented: $choosesImage, allowedContentTypes: [.image]) { result in
            guard case .success(let file) = result else { return }
            settings.update { $0.useBackgroundImage(file.path) }
        }
    }

    private var textSection: some View {
        Section("Text") {
            Picker("Font", selection: settings.binding(\.fontName)) {
                Text("System").tag(String?.none)
                ForEach(fonts) { Text($0.family).tag(Optional($0.id)) }
                // A font that is gone stays in the settings, for when it comes back.
                if let name = shown.fontName, !fonts.contains(where: { $0.id == name }) {
                    Text("\(name) (not found)").tag(Optional(name))
                }
            }
            SliderRow(
                title: "Line spacing", value: settings.binding(\.lineSpacing), range: AppSettings.lineSpacings, step: 0.05
            ) { $0.formatted(.number.precision(.fractionLength(2))) }
            SliderRow(
                title: "Space around the text", value: settings.binding(\.padding), range: AppSettings.paddings, step: 1
            ) { "\(Int($0)) pt" }
            SettingsNote("Claude Code has colours of its own. Type /theme in it to choose some that fit.")
        }
    }

    private var cursorSection: some View {
        Section("Cursor") {
            Picker("Shape", selection: settings.binding(\.cursorShape)) {
                ForEach(CursorShape.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            Toggle("Blink", isOn: settings.binding(\.cursorBlinks))
        }
    }

    private var backgroundSection: some View {
        Section("Background") {
            SliderRow(title: "Opacity", value: settings.binding(\.opacity), range: AppSettings.opacities, step: 0.05) {
                $0.formatted(.percent.precision(.fractionLength(0)))
            }
            Toggle("Blur what is behind the window", isOn: settings.binding(\.blursBehind))
                .disabled(shown.opacity == 1)
            LabeledContent("Image") {
                HStack {
                    Text(shown.backgroundImage.map { ($0 as NSString).lastPathComponent } ?? "None")
                        .lineLimit(1).truncationMode(.middle).foregroundStyle(Color(Theme.mutedText))
                    Button("Choose…") { choosesImage = true }.accessibilityLabel("Choose a background image")
                    if shown.backgroundImage != nil {
                        Button("Remove") { settings.update { $0.backgroundImage = nil } }
                            .accessibilityLabel("Remove the background image")
                    }
                }
            }
            SettingsNote("Text always stays solid. The image shows when the opacity is below 100%. With Reduce transparency on in the Mac's settings, the background is solid too.")
        }
    }

    private var windowSection: some View {
        Section("Window") {
            Toggle("Sidebar", isOn: settings.binding(\.showsSidebar))
            Toggle("Mini-map", isOn: settings.binding(\.showsMiniMap))
            Toggle("Compact mode", isOn: settings.binding(\.compact))
            Toggle("Animations", isOn: settings.binding(\.animates))
        }
    }
}

extension SettingsStore {
    func binding<Value>(_ field: WritableKeyPath<AppSettings, Value>) -> Binding<Value> {
        Binding(get: { self.settings[keyPath: field] }, set: { value in self.update { $0[keyPath: field] = value } })
    }
}

extension CursorShape {
    fileprivate var title: String {
        switch self {
        case .block: return "Block"
        case .bar: return "Bar"
        case .underline: return "Underline"
        }
    }
}

struct SettingsNote: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.system(size: 12)).foregroundStyle(Color(Theme.mutedText))
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A slider with its value beside it. The arrow buttons make small steps, also from the keyboard.
private struct SliderRow: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let text: (Double) -> String

    var body: some View {
        LabeledContent(title) {
            HStack {
                // Rounded here. With a step of its own, the slider would draw a mark for each one.
                Slider(value: Binding(get: { value }, set: { value = rounded($0) }), in: range)
                    .frame(width: 180)
                    .accessibilityLabel(title)
                    .accessibilityValue(text(value))
                Text(text(value)).monospacedDigit().frame(width: 48, alignment: .trailing).accessibilityHidden(true)
                Stepper(title, value: Binding(get: { value }, set: { value = rounded($0) }), in: range, step: step)
                    .labelsHidden()
                    .accessibilityValue(text(value))
            }
        }
    }

    private func rounded(_ value: Double) -> Double {
        ((value / step).rounded() * step).limited(to: range)
    }
}
