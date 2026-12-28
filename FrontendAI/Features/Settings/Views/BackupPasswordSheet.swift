import SwiftUI

enum BackupTransfer: Identifiable {
    case export(files: [StoreRecoveryFileSnapshot], prefix: String, live: Bool, full: Bool)
    case unlock(URL, retry: Bool)

    var id: String {
        switch self {
        case let .export(_, prefix, _, _): prefix
        case let .unlock(url, _): url.absoluteString
        }
    }

    var title: String {
        switch self {
        case let .export(_, _, _, full): full ? "Export Full Backup" : "Export Database"
        case .unlock: "Unlock Backup"
        }
    }
}

struct BackupPasswordSheet: View {
    let transfer: BackupTransfer
    let submit: (String?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var encrypt = true
    @State private var password = ""
    @State private var confirmation = ""

    private var isExport: Bool {
        if case .export = transfer { return true }
        return false
    }

    private var canSubmit: Bool {
        if !isExport { return !password.isEmpty }
        return !encrypt || (!password.isEmpty && password == confirmation)
    }

    var body: some View {
        NavigationStack {
            Form {
                switch transfer {
                case .export:
                    exportOptions
                case let .unlock(_, retry):
                    Section {
                        if retry {
                            Text("The password is incorrect or the file is damaged. Try again or choose another backup.")
                                .foregroundStyle(.red)
                        }
                        SecureField("Backup password", text: $password)
                            .textContentType(.password)
                    } footer: {
                        Text("Import saves a decrypted recovery copy inside the app, even if you choose to restore it later. The original file stays encrypted.")
                    }
                }
                Label {
                    if isExport {
                        Text("For a full or encrypted backup, allow about twice the size of your data in free space on this device.")
                    } else {
                        Text("Leave room on this device for the imported copy and temporary files.")
                    }
                } icon: {
                    Image(systemName: "externaldrive")
                }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
            }
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .navigationTitle(transfer.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isExport ? "Export" : "Import") {
                        submit(encrypt ? password : nil)
                    }
                    .disabled(!canSubmit)
                }
            }
        }
    }

    private var exportOptions: some View {
        Section {
            Toggle("Encrypt with Password", isOn: $encrypt)
                .onChange(of: encrypt) {
                    password = ""
                    confirmation = ""
                }
            if encrypt {
                SecureField("Backup password", text: $password)
                    .textContentType(.newPassword)
                SecureField("Confirm password", text: $confirmation)
                    .textContentType(.newPassword)
                if !confirmation.isEmpty && password != confirmation {
                    Text("Passwords do not match.")
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }
        } footer: {
            if encrypt {
                Text("AES-256-GCM protects your backup. Choose a long, unique password and keep it safe. A forgotten password cannot be recovered.")
            } else {
                Text("Anyone with the exported file can read your chats, including private conversations.")
            }
        }
    }
}
