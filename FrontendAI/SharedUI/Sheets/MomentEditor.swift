import SwiftUI
import SwiftData

struct MomentEditor: View {
    let moment: ChatMoment
    @State private var design: MomentDesign
    @State private var loading = false
    @State private var failed = false
    @State private var choosingFont = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    init(moment: ChatMoment) {
        self.moment = moment
        _design = State(initialValue: moment.design)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    MomentFace(moment: moment, design: design)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                }
                Section("Background") {
                    MomentPalettePicker(design: $design)
                    if design.palette == .custom {
                        ColorPicker("Top", selection: color(\.top), supportsOpacity: false)
                        ColorPicker("Bottom", selection: color(\.bottom), supportsOpacity: false)
                        ColorPicker("Wave", selection: color(\.highlight), supportsOpacity: false)
                    }
                    if moment.history.storyCover != nil && design.photo == nil {
                        Toggle("Use Story Cover", isOn: $design.useStoryCover)
                    }
                    StoryCoverPicker(data: $design.photo, loading: $loading, title: "Choose Background")
                        .foregroundStyle(.primary)
                }
                Section {
                    Menu {
                        ForEach(MomentDesign.Typeface.allCases, id: \.self) { face in
                            Button {
                                design.typeface = face
                                design.customFontName = nil
                            } label: {
                                if design.customFontName == nil && design.typeface == face {
                                    Label(face.rawValue, systemImage: "checkmark")
                                } else {
                                    Text(face.rawValue)
                                }
                            }
                        }
                        Divider()
                        Button("Choose Font…", systemImage: "textformat") { choosingFont = true }
                    } label: {
                        LabeledContent("Font") {
                            HStack(spacing: 6) {
                                Text(design.customFontName ?? design.typeface.rawValue).lineLimit(1)
                                Image(systemName: "chevron.up.chevron.down").font(.footnote.weight(.medium))
                            }
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Font")
                    .accessibilityValue(design.customFontName ?? design.typeface.rawValue)
                    .accessibilityIdentifier("moment.font")
                    Toggle("Animate Waves", isOn: $design.motion)
                    VStack(alignment: .leading) {
                        Text("Dither Intensity")
                        Slider(value: $design.strength, in: 0...1).accessibilityLabel("Dither intensity")
                    }
                    if design.motion {
                        VStack(alignment: .leading) {
                            Text("Wave Speed")
                            Slider(value: Binding(get: { 28 - design.duration }, set: { design.duration = 28 - $0 }),
                                   in: 4...24).accessibilityLabel("Wave speed")
                        }
                    }
                } footer: {
                    Text("Motion pauses when Reduce Motion or Low Power Mode is on.")
                }
            }
            .navigationTitle("Customize Moment")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(loading) }
            }
            .sheet(isPresented: $choosingFont) {
                MomentFontPicker { name in
                    if let name { design.customFontName = name }
                    choosingFont = false
                }
            }
            .alert("Couldn’t Save Changes", isPresented: $failed) { Button("OK", role: .cancel) {} }
        }
    }

    private func color(_ path: WritableKeyPath<MomentDesign, UInt32>) -> Binding<Color> {
        Binding {
            Color.moment(design[keyPath: path])
        } set: { color in
            let rgb = color.resolve(in: EnvironmentValues())
            func channel(_ v: Float) -> UInt32 { UInt32((max(0, min(1, v)) * 255).rounded()) }
            design[keyPath: path] = channel(rgb.red) << 16 | channel(rgb.green) << 8 | channel(rgb.blue)
        }
    }

    private func save() {
        guard moment.message.modelContext === context, moment.message.bookmarkedAt != nil else { dismiss(); return }
        do {
            moment.message.momentDesignData = try PropertyListEncoder().encode(design)
            try context.save()
            dismiss()
        } catch {
            context.rollback()
            failed = true
        }
    }
}

private struct MomentFontPicker: UIViewControllerRepresentable {
    let finish: (String?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(finish: finish) }

    func makeUIViewController(context: Context) -> UIFontPickerViewController {
        let options = UIFontPickerViewController.Configuration()
        options.includeFaces = true
        let controller = UIFontPickerViewController(configuration: options)
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: UIFontPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIFontPickerViewControllerDelegate {
        let finish: (String?) -> Void
        init(finish: @escaping (String?) -> Void) { self.finish = finish }

        func fontPickerViewControllerDidPickFont(_ viewController: UIFontPickerViewController) {
            finish(viewController.selectedFontDescriptor?.postscriptName)
        }

        func fontPickerViewControllerDidCancel(_ viewController: UIFontPickerViewController) { finish(nil) }
    }
}

private struct MomentPalettePicker: View {
    @Binding var design: MomentDesign
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        if size.isAccessibilitySize {
            Picker("Palette", selection: $design.palette) {
                ForEach(MomentDesign.Palette.allCases, id: \.self) { item in
                    Text(item.rawValue).tag(item)
                }
            }
        } else {
            HStack(spacing: 7) {
                ForEach(MomentDesign.Palette.allCases, id: \.self) { item in
                    let selected = item == design.palette
                    Button { design.palette = item } label: {
                        VStack(spacing: 6) {
                            swatch(item)
                                .frame(height: 40)
                                .clipShape(.rect(cornerRadius: 11))
                                .overlay {
                                    if selected {
                                        RoundedRectangle(cornerRadius: 11).strokeBorder(.primary, lineWidth: 2)
                                        Image(systemName: "checkmark.circle.fill")
                                            .symbolRenderingMode(.palette)
                                            .foregroundStyle(.black, .white)
                                    }
                                }
                            Text(item.rawValue)
                                .font(.caption.weight(selected ? .semibold : .regular))
                                .lineLimit(1).minimumScaleFactor(0.7)
                                .foregroundStyle(selected ? .primary : .secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(item.rawValue)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(.vertical, 4)
        }
    }

    @ViewBuilder
    private func swatch(_ item: MomentDesign.Palette) -> some View {
        if item == .harbor {
            Color.clear.overlay(alignment: .trailing) { Image(.momentHarbor).resizable().scaledToFill() }
        } else {
            let (top, bottom, highlight) = MomentDesign(palette: item, top: design.top, bottom: design.bottom,
                                                        highlight: design.highlight).colors
            LinearGradient(colors: [top, highlight, bottom], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }
}
