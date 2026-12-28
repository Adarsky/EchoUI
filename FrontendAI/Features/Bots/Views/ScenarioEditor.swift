import SwiftUI

struct ScenarioEditor: View {
    @Binding var scenarios: [StoryScenario]
    @Binding var editing: StoryScenario?

    var body: some View {
        Section {
            ForEach(scenarios) { item in
                Button {
                    editing = item
                } label: {
                    HStack(spacing: 12) {
                        StoryCover(data: item.cover, height: 44)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.title).foregroundStyle(.primary)
                            if !item.greeting.isEmpty {
                                Text(item.greeting).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            }
                        }
                    }
                }
            }
            .onDelete { scenarios.remove(atOffsets: $0) }
            .onMove { scenarios.move(fromOffsets: $0, toOffset: $1) }

            Button("Add Scenario", systemImage: "plus") { editing = StoryScenario() }
                .accessibilityIdentifier("scenario.add")
        } header: {
            Text("Scenarios")
        } footer: {
            Text("Offer a choice of openings for new chats. Existing stories keep their original settings.")
        }
    }
}

struct ScenarioForm: View {
    @State var draft: StoryScenario
    let save: (StoryScenario) -> Void
    @State private var loading = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Scenario title", text: $draft.title)
                        .accessibilityIdentifier("scenario.title")
                        .onChange(of: draft.title) { _, value in draft.title = String(value.prefix(100)) }
                    StoryCoverPicker(data: $draft.cover, loading: $loading)
                }
                Section("Opening message") {
                    TextField("How does this story begin?", text: $draft.greeting, axis: .vertical)
                        .lineLimit(3...10)
                        .accessibilityIdentifier("scenario.greeting")
                }
                Section {
                    TextField("Setting, roles and goals…", text: $draft.prompt, axis: .vertical)
                        .lineLimit(4...12)
                        .accessibilityIdentifier("scenario.prompt")
                } header: {
                    Text("Story instructions")
                } footer: {
                    Text("Sent to the model alongside the character description for this story only.")
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Scenario")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        save(draft.normalized)
                        dismiss()
                    }
                    .disabled(draft.normalized.title.isEmpty || loading)
                }
            }
        }
    }
}
