import SwiftUI

struct StoreRecoveryFileRow: View {
    let file: StoreRecoveryFileSnapshot

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(file.name)
                    .lineLimit(1)
                Text(file.modifiedAt, style: .time)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(ByteCountFormatter.string(fromByteCount: file.byteCount, countStyle: .file))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }
}
