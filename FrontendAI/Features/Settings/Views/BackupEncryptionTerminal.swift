import SwiftUI

struct BackupEncryptionTerminal: View {
    let progress: BackupEncryptionProgress
    let cancel: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let mint = Color(red: 0.39, green: 0.97, blue: 0.75)
    private static let cyan = Color(red: 0.45, green: 0.83, blue: 1)
    private static let secondary = Color(red: 0.66, green: 0.73, blue: 0.78)

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    TimelineView(.periodic(from: progress.startedAt, by: reduceMotion ? 0.25 : 0.1)) { context in
                        let sample = progress.sample
                        let elapsed = max(0, (sample.finishedAt ?? context.date).timeIntervalSince(progress.startedAt))
                        let tick = reduceMotion ? 0 : Int(elapsed * 10)
                        VStack(spacing: 0) {
                            header(seconds: Int(elapsed))
                            VStack(spacing: 20) {
                                steps(sample.event, tick: tick)
                                meter(sample, date: context.date, tick: tick)
                            }
                            .padding(18)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(sample.event.action)
                            .accessibilityValue(sample.blocks?.accessibilityValue ?? "")
                            .accessibilityAddTraits(.updatesFrequently)
                            .accessibilityIdentifier("backup.encryption.status")
                        }
                    }
                    footer
                }
                .font(.system(.subheadline, design: .monospaced))
                .foregroundStyle(.white)
                .frame(maxWidth: 430)
                .background(
                    LinearGradient(colors: [Color(red: 0.07, green: 0.12, blue: 0.14),
                                            Color(red: 0.045, green: 0.065, blue: 0.10)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                )
                .clipShape(.rect(cornerRadius: 22))
                .overlay { RoundedRectangle(cornerRadius: 22).stroke(.white.opacity(0.15)) }
                .shadow(color: .black.opacity(0.3), radius: 22, y: 12)
                .padding(16)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background { Color.black.opacity(0.55).ignoresSafeArea() }
        .accessibilityAddTraits(.isModal)
    }

    private func header(seconds: Int) -> some View {
        HStack(spacing: 8) {
            Text(verbatim: ">_")
                .foregroundStyle(Self.mint)
                .fontWeight(.bold)
            Text("echoui backup \(Text(verbatim: "--encrypt").foregroundStyle(Self.mint))")
                .fontWeight(.semibold)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            Text(verbatim: String(format: "%02d:%02d", seconds / 60, seconds % 60))
                .foregroundStyle(Self.secondary)
        }
        .font(.system(.footnote, design: .monospaced))
        .padding(.horizontal, 18)
        .padding(.vertical, 15)
        .background(.white.opacity(0.045))
        .accessibilityHidden(true)
    }

    private func steps(_ event: BackupEncryptionEvent, tick: Int) -> some View {
        let pending = ["Collect files", "Create database snapshot", "Derive key with PBKDF2",
                       "Encrypt file list", "Encrypt data", "Sync archive to disk"]
        let done = ["Files collected", "Snapshot without API keys", "PBKDF2 key derived",
                    "File list encrypted", "Data encrypted", "Archive synced to disk"]
        let spinner = reduceMotion ? ">>" : ["|", "/", "–", "\\"][tick % 4]
        return VStack(alignment: .leading, spacing: 9) {
            ForEach(pending.indices, id: \.self) { index in
                let active = index == event.step
                let complete = index < event.step
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(verbatim: complete ? "[ok]" : active ? "[\(spinner)]" : "[..]")
                        .frame(minWidth: 34)
                        .foregroundStyle(complete ? Self.mint : active ? Self.cyan : Self.secondary)
                    Text(verbatim: complete ? done[index] : active ? event.action : pending[index])
                        .foregroundStyle(active ? .white : Self.secondary)
                        .fontWeight(active ? .semibold : .regular)
                        .overlay(alignment: .trailing) {
                            if active && !reduceMotion {
                                Rectangle()
                                    .fill(Self.mint)
                                    .frame(width: 7, height: 14)
                                    .offset(x: 10)
                                    .opacity(tick % 10 < 6 ? 1 : 0)
                            }
                        }
                        .padding(.trailing, 10)
                }
                .opacity(active || complete ? 1 : 0.72)
            }
        }
        .font(.system(.footnote, design: .monospaced))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func meter(_ sample: BackupEncryptionProgress.Sample, date: Date, tick: Int) -> some View {
        let blocks = sample.blocks
        return VStack(spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: blocks?.label ?? "Preparing blocks")
                    .fontWeight(.semibold)
                Spacer(minLength: 6)
                Text(verbatim: blocks?.percent ?? "—")
                    .font(.system(.title2, design: .monospaced).bold())
                    .foregroundStyle(Self.mint)
            }
            .minimumScaleFactor(0.75)
            Canvas { context, size in
                let count = max(1, Int(size.width / 9))
                let pitch = size.width / Double(count)
                let head = (tick * 2) % (count + 9)
                let gradient = GraphicsContext.Shading.linearGradient(
                    Gradient(colors: [Self.cyan, Self.mint]), startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0)
                )
                for index in 0..<count {
                    let x = Double(index) / Double(count)
                    let rect = CGRect(x: x * size.width, y: 0, width: pitch - 2, height: size.height)
                    let slot = Path(roundedRect: rect, cornerRadius: 1.5)
                    context.fill(slot, with: .color(.white.opacity(0.12)))
                    if let blocks {
                        let amount = min(1, max(0, (blocks.fraction - x) * Double(count)))
                        guard amount > 0 else { continue }
                        let fill = CGRect(origin: rect.origin, size: CGSize(width: amount * rect.width, height: rect.height))
                        let path = Path(roundedRect: fill, cornerRadius: 1.5)
                        context.fill(path, with: gradient)
                        if !reduceMotion && blocks.fraction < 1 {
                            let glow = max(0, 1 - Double(abs(head - index)) / 5)
                            context.fill(path, with: .color(.white.opacity(glow * 0.6)))
                        }
                    } else if !reduceMotion && (0...8).contains(head - index) {
                        context.fill(slot, with: .color(Self.cyan.opacity(1 - Double(head - index) / 9)))
                    }
                }
            }
            .frame(height: 17)
            HStack {
                Text(verbatim: blocks?.volume ?? "Keep the app open")
                Spacer(minLength: 4)
                if let speed = sample.bytesPerSecond(at: date) {
                    Text(verbatim: "\(BackupEncryptionProgress.Blocks.size(speed))/s")
                }
            }
            .font(.system(.caption, design: .monospaced))
            .foregroundStyle(Self.secondary)
        }
    }

    private var footer: some View {
        HStack {
            Label("AES-256-GCM", systemImage: "lock.fill")
                .font(.system(.footnote, design: .monospaced).weight(.medium))
                .foregroundStyle(Self.mint)
            Spacer()
            Button("Cancel", role: .cancel, action: cancel)
                .buttonStyle(.bordered)
                .tint(.white)
                .accessibilityIdentifier("backup.encryption.cancel")
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .overlay(alignment: .top) { Divider().overlay(.white.opacity(0.16)) }
    }
}

private extension BackupEncryptionEvent {
    var step: Int {
        switch self {
        case .collecting: 0
        case .snapshot: 1
        case .derivingKey: 2
        case .manifest: 3
        case .block: 4
        case .syncing: 5
        case .ready: 6
        }
    }

    var action: String {
        switch self {
        case .collecting: "Collecting files"
        case .snapshot: "Copying database"
        case .derivingKey: "Deriving PBKDF2 key"
        case .manifest: "Encrypting file list"
        case .block(let kind, _, _, _, _):
            switch kind {
            case .database: "Encrypting database"
            case .preferences: "Encrypting settings"
            case .wallpaper: "Encrypting wallpapers"
            case .draft: "Encrypting drafts"
            }
        case .syncing: "Syncing archive to disk"
        case .ready: "Encrypted backup ready"
        }
    }
}

private extension BackupEncryptionProgress.Blocks {
    var label: String { "Block \(number) / \(count)" }
    var percent: String { String(format: "%.1f%%", floor(fraction * 1000) / 10) }
    var volume: String { "\(Self.size(Double(completed))) / \(Self.size(Double(total)))" }
    var accessibilityValue: String { "Block \(number) of \(count), \(percent) encrypted, \(volume)" }

    static func size(_ bytes: Double) -> String {
        switch bytes {
        case 0..<1024: String(format: "%.0f B", bytes)
        case 1024..<1_048_576: String(format: "%.1f KiB", bytes / 1024)
        case 1_048_576..<1_073_741_824: String(format: "%.1f MiB", bytes / 1_048_576)
        default: String(format: "%.2f GiB", bytes / 1_073_741_824)
        }
    }
}
