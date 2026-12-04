import AppKit
import SwiftUI

// The editor's views only bind to `ElementEditorModel`; which properties apply comes from `ElementType.traits`.
// No `@State`: it does not compile with command-line-tools `swiftc`, so local state lives in small ObservableObjects.

// MARK: Names

private extension ElementType {
    var title: String {
        switch self {
        case .usageText: return "Spend (text)"
        case .budgetText: return "Budget (text)"
        case .percentText: return "Percent of budget (text)"
        case .remainingText: return "Remaining (text)"
        case .pie: return "Pie"
        case .ring: return "Ring"
        case .barHorizontal: return "Bar, horizontal"
        case .barVertical: return "Bar, vertical"
        case .dot: return "Dot"
        }
    }
}

private extension Scope {
    var title: String {
        switch self {
        case .day: return "Day"
        case .week: return "Week"
        case .month: return "Month"
        }
    }

    var lowercased: String { title.lowercased() }
}

/// How an element's color is chosen. `ElementColor` has the hex inside `.fixedHex`, so the mode is its own small type.
private enum ColorMode: String, CaseIterable, Identifiable {
    case standard = "Budget pace", menuBar = "Menu bar", custom = "Custom"
    var id: String { rawValue }

    init(_ color: ElementColor) {
        switch color {
        case .standard: self = .standard
        case .fixedAuto: self = .menuBar
        case .fixedHex: self = .custom
        }
    }
}

/// The color a "Custom" choice starts with, until the user picks one.
private let startingCustomColor = HexColor("#ff8800")!

// MARK: Root

struct ElementEditorView: View {
    @ObservedObject var model: ElementEditorModel
    var openBudget: (Scope) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            ScrollView {
                VStack(spacing: 10) {
                    if model.rows.isEmpty { emptyNote }
                    ForEach(model.rows) { row in
                        ElementCard(model: model, row: row, openBudget: openBudget)
                    }
                }
                .padding(.trailing, 2)
            }
        }
        .padding(16)
        .frame(minWidth: 460, idealWidth: 500, maxWidth: .infinity, minHeight: 320, idealHeight: 560, maxHeight: .infinity)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Menu bar elements").font(.headline)
            Spacer()
            if !model.canAdd {
                Text("The most is \(MenuBar.maxElements). Remove one to add another.")
                    .font(.caption).foregroundColor(.secondary)
            }
            Button("Add element") { model.add() }.disabled(!model.canAdd)
        }
    }

    private var emptyNote: some View {
        Text("No elements. The menu bar shows a small empty pie so you can still open the menu.")
            .font(.callout).foregroundColor(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
    }
}

// MARK: One element

private struct ElementCard: View {
    @ObservedObject var model: ElementEditorModel
    let row: ElementEditorModel.Row
    var openBudget: (Scope) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            titleBar
            warning
            typeAndScope
            ColorRow(model: model, id: row.id, color: row.element.color)
            LabelRow(title: "Before", label: model.binding(row.id, \.labelPrefix, fallback: .empty))
            LabelRow(title: "After", label: model.binding(row.id, \.labelSuffix, fallback: .empty))
            if row.element.applies(.centsBelow) { CentsRow(model: model, row: row) }
            if row.element.applies(.marker) { markerRow }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(nsColor: .separatorColor)))
    }

    private var position: String {
        "\(model.index(of: row.id).map { $0 + 1 } ?? 0)"
    }

    private var titleBar: some View {
        HStack(spacing: 6) {
            Text("\(position). \(row.element.type.title) · \(row.element.scope.title)").fontWeight(.semibold)
            Spacer()
            iconButton("chevron.up", help: "Move left", enabled: model.canMoveUp(row.id)) { model.moveUp(row.id) }
            iconButton("chevron.down", help: "Move right", enabled: model.canMoveDown(row.id)) { model.moveDown(row.id) }
            iconButton("plus.square.on.square", help: model.canAdd ? "Duplicate" : "Duplicate (the menu bar is full)",
                       enabled: model.canAdd) { model.duplicate(row.id) }
            iconButton("trash", help: "Remove", enabled: true) { model.remove(row.id) }
        }
    }

    private func iconButton(_ symbol: String, help: String, enabled: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol) }
            .buttonStyle(.borderless)
            .disabled(!enabled)
            .help(help)
    }

    @ViewBuilder private var warning: some View {
        if let scope = model.fieldToFix(row.element) {
            HStack(spacing: 4) {
                Text("⚠").foregroundColor(.orange)
                Text("This needs a \(scope.lowercased) budget to show anything useful.")
                Button("Set it…") { openBudget(scope) }.buttonStyle(.link)
            }
            .font(.callout)
        }
    }

    private var typeAndScope: some View {
        HStack {
            Picker("Show", selection: model.binding(row.id, \.type, fallback: row.element.type)) {
                ForEach(ElementType.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .frame(maxWidth: 260)
            Picker("For", selection: model.binding(row.id, \.scope, fallback: row.element.scope)) {
                ForEach(Scope.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 220)
            Spacer(minLength: 0)
        }
    }

    private var markerRow: some View {
        let marker = model.binding(row.id, \.marker, fallback: Marker?.none)
        return Toggle("Mark where today begins", isOn: Binding(get: { marker.wrappedValue == .today },
                                                              set: { marker.wrappedValue = $0 ? .today : .off }))
    }
}

// MARK: Color

/// Holds what is being typed into the hex field, which is not a valid color until it is complete.
private final class HexFieldModel: ObservableObject {
    @Published var text: String
    init(_ text: String) { self.text = text }
}

private struct HexField: View {
    @StateObject private var typed: HexFieldModel
    let stored: HexColor
    var choose: (HexColor) -> Void

    init(stored: HexColor, choose: @escaping (HexColor) -> Void) {
        _typed = StateObject(wrappedValue: HexFieldModel(stored.text))
        self.stored = stored
        self.choose = choose
    }

    private var isValid: Bool { HexColor(typed.text) != nil }

    var body: some View {
        HStack(spacing: 4) {
            TextField("#rrggbb", text: Binding(get: { typed.text }, set: { edited($0) }), onCommit: snapBack)
                .textFieldStyle(.roundedBorder)
                .font(.system(.body, design: .monospaced))
                .frame(width: 84)
            if !isValid { Text("#rrggbb").font(.caption).foregroundColor(.red) }
        }
        // A color picked in the panel arrives as a new stored value; show it.
        .onChange(of: stored) { typed.text = $0.text }
    }

    private func edited(_ text: String) {
        typed.text = text
        if let hex = HexColor(text), hex != stored { choose(hex) }
    }

    /// Return (or the model changing) puts the stored color back when the text is not a complete color.
    private func snapBack() { typed.text = stored.text }
}

private struct ColorRow: View {
    @ObservedObject var model: ElementEditorModel
    let id: UUID
    let color: ElementColor

    var body: some View {
        HStack {
            Picker("Color", selection: Binding(get: { ColorMode(color) }, set: setMode)) {
                ForEach(ColorMode.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 300)
            if case .fixedHex(let hex) = color {
                ColorPicker("", selection: Binding(get: { swiftUIColor(hex) }, set: { pick($0) }), supportsOpacity: false)
                    .labelsHidden()
                HexField(stored: hex) { hex in model.update(id) { $0.color = .fixedHex(hex) } }
            }
            Spacer(minLength: 0)
        }
    }

    private func setMode(_ mode: ColorMode) {
        guard mode != ColorMode(color) else { return }
        model.update(id) {
            switch mode {
            case .standard: $0.color = .standard
            case .menuBar: $0.color = .fixedAuto
            case .custom: $0.color = .fixedHex(startingCustomColor)
            }
        }
    }

    private func swiftUIColor(_ hex: HexColor) -> Color {
        Color(.sRGB, red: Double(hex.red) / 255, green: Double(hex.green) / 255, blue: Double(hex.blue) / 255, opacity: 1)
    }

    /// The panel's color as `#rrggbb` in sRGB; the stored value is always that text, never a color object.
    private func pick(_ color: Color) {
        guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return }
        func channel(_ value: CGFloat) -> Int { Int((value * 255).rounded()) }
        let text = String(format: "#%02x%02x%02x", channel(rgb.redComponent), channel(rgb.greenComponent), channel(rgb.blueComponent))
        if let hex = HexColor(text) { model.update(id) { $0.color = .fixedHex(hex) } }
    }
}

// MARK: Labels

private struct LabelRow: View {
    let title: String
    let label: Binding<ElementLabel>

    var body: some View {
        HStack {
            Text("\(title):").frame(width: 48, alignment: .trailing)
            // Whitespace is significant: the text is stored exactly as typed.
            TextField("no text", text: Binding(get: { label.wrappedValue.text }, set: { label.wrappedValue.text = $0 }))
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 180)
            Toggle("in the element's color", isOn: Binding(get: { label.wrappedValue.color == .element },
                                                         set: { label.wrappedValue.color = $0 ? .element : .menuBarColor }))
            Spacer(minLength: 0)
        }
    }
}

// MARK: Cents

private struct CentsRow: View {
    @ObservedObject var model: ElementEditorModel
    let row: ElementEditorModel.Row

    /// The usual thresholds, plus the element's own when an import set another.
    private var choices: [Double] {
        let current = row.element.centsBelow?.threshold ?? CentsSetting.default.threshold
        return Settings.centsBelowChoices.contains(current) ? Settings.centsBelowChoices : (Settings.centsBelowChoices + [current]).sorted()
    }

    private var threshold: Binding<Double> {
        Binding(get: { row.element.centsBelow?.threshold ?? CentsSetting.default.threshold },
                set: { value in model.update(row.id) { $0.centsBelow = CentsSetting.below(value).canonical } })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Show cents below:").frame(width: 120, alignment: .trailing)
                Picker("", selection: threshold) {
                    ForEach(choices, id: \.self) { Text(Format.centsThreshold($0)).tag($0) }
                }
                .labelsHidden()
                .frame(width: 120)
                if row.element.centsBelow != .always {
                    Text("$12.34 below it, $123 at or above.").font(.caption).foregroundColor(.secondary)
                }
                Spacer(minLength: 0)
            }
            if row.element.centsBelow == .always { easterEgg }
        }
    }

    /// Shown only when "always show cents" is picked: a tiny, half-see-through confused face and a question.
    private var easterEgg: some View {
        HStack(spacing: 6) {
            if let image = model.easterEggImage {
                Image(nsImage: image)
                    .resizable().scaledToFit()
                    .frame(width: 24, height: 24)
                    .cornerRadius(6)
                    .opacity(0.5)
                    .help("???")
            }
            Text(model.phrase(for: row.id)).font(.caption).italic().foregroundColor(.secondary)
        }
        .padding(.leading, 126)
    }
}
