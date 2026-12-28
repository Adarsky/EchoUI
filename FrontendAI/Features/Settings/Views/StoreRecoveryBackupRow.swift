import SwiftUI

struct StoreRecoveryBackupRow: View {
    let backup: StoreBackupSnapshot
    let isScheduledForRestore: Bool
    let isLastBackup: Bool
    let restore: () -> Void
    let export: () -> Void
    let delete: () -> Void
    @State private var isShowingDeleteConfirmation = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(backup.name)
                .font(.headline)
                .lineLimit(2)
            if backup.includesAppData {
                Label("Full Backup", systemImage: "archivebox")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            HStack {
                Text(backup.modifiedAt, style: .date)
                Spacer()
                Text(ByteCountFormatter.string(fromByteCount: backup.totalByteCount, countStyle: .file))
                    .monospacedDigit()
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)

            ForEach(backup.files) { file in
                StoreRecoveryFileRow(file: file)
                    .font(.caption)
            }

            Button(action: restore) {
                Label("Restore This Backup", systemImage: "arrow.clockwise")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)

            Button(action: export) {
                Label("Export This Backup", systemImage: "square.and.arrow.up")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)

            Button(role: .destructive) {
                isShowingDeleteConfirmation = true
            } label: {
                Label("Delete This Backup", systemImage: "trash")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(isScheduledForRestore || isLastBackup)
            .confirmationDialog(
                "Delete this backup?",
                isPresented: $isShowingDeleteConfirmation,
                titleVisibility: .visible
            ) {
                Button("Delete Backup", role: .destructive, action: delete)
            } message: {
                Text("Delete \(backup.name)? Current chats stay on this device. This backup cannot be recovered after deletion.")
            }

            if isScheduledForRestore {
                Label("Scheduled for restore", systemImage: "clock.arrow.circlepath")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if isLastBackup {
                Text("Kept as the last recovery backup.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}
