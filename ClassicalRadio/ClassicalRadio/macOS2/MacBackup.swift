#if os(macOS)
import SwiftUI
import UniformTypeIdentifiers

/// What the File menu asks the window for.
enum MacBackupRequest {
    case save
    case restore
}

extension View {
    /// Saves a backup where the user says, and restores one after asking. The words are the phone's.
    func macBackup(_ request: Binding<MacBackupRequest?>) -> some View {
        modifier(MacBackupDialogs(request: request))
    }
}

private struct MacBackupDialogs: ViewModifier {
    @Binding var request: MacBackupRequest?

    @EnvironmentObject private var store: SubscriptionStore
    @EnvironmentObject private var player: AudioPlayerManager

    @State private var exported: MacBackupFile?
    @State private var isExporting = false
    @State private var pendingBackup: AppBackup?
    @State private var notice: (title: String, message: String)?

    func body(content: Content) -> some View {
        content
            // On a view of its own: two file dialogs on one view do not both show.
            .background {
                Color.clear.fileExporter(
                    isPresented: $isExporting,
                    document: exported,
                    contentType: .json,
                    defaultFilename: exported?.backup.fileName
                ) { result in
                    if case .failure(let error) = result {
                        print("[ClassicalRadio][Backup] \(error)")
                        notice = ("没能备份", AppBackup.couldNotSave)
                    }
                }
            }
            // Taken once: the dialog writes the file after it has closed, and the player changes all the time.
            .onChange(of: request) { _, new in
                if new == .save {
                    exported = MacBackupFile(AppBackup(store: store, player: player))
                    isExporting = true
                    request = nil
                }
            }
            .fileImporter(isPresented: isRequested(.restore), allowedContentTypes: [.json]) { result in
                do {
                    pendingBackup = try AppBackup(fileAt: result.get())
                } catch {
                    notice = ("读不了这个文件", "请选「备份」存下来的那个文件。")
                }
            }
            .alert("从这个备份恢复？", isPresented: Binding(
                get: { pendingBackup != nil },
                set: { if !$0 { pendingBackup = nil } }
            ), presenting: pendingBackup) { backup in
                Button("取消", role: .cancel) {}
                Button("恢复") {
                    notice = ("已恢复", backup.restore(into: store, player: player))
                }
            } message: { backup in
                Text(backup.summary + "\n\n" + AppBackup.keepsWhatIsHere)
            }
            .alert(notice?.title ?? "", isPresented: Binding(
                get: { notice != nil },
                set: { if !$0 { notice = nil } }
            )) {
                Button("好", role: .cancel) {}
            } message: {
                Text(notice?.message ?? "")
            }
    }

    private func isRequested(_ kind: MacBackupRequest) -> Binding<Bool> {
        Binding(
            get: { request == kind },
            set: { if !$0 { request = nil } }
        )
    }
}

private struct MacBackupFile: FileDocument {
    static let readableContentTypes = [UTType.json]

    let backup: AppBackup

    init(_ backup: AppBackup) {
        self.backup = backup
    }

    init(configuration: ReadConfiguration) throws {
        backup = try AppBackup(data: configuration.file.regularFileContents ?? Data())
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        try FileWrapper(regularFileWithContents: backup.encoded())
    }
}
#endif
