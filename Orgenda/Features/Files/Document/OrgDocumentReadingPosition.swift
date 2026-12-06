import Foundation

/// A source anchor shared by Preview and Edit. Scroll frames never publish
/// SwiftUI state; only a throttled checkpoint is written to local defaults,
/// avoiding cancelling and spawning a new Task on every 120Hz scroll frame.
@MainActor
final class OrgDocumentReadingPosition {
    private(set) var sourceByte: Int
    private var lastSavedByte: Int
    private let defaults: UserDefaults
    private let key: String
    private var saveTask: Task<Void, Never>?

    init(store: WorkspaceStore, path: String) {
        defaults = store.connectionDefaults
        let workspace = store.storageConnection?.id.uuidString ?? store.workspaceFileSessionID.uuidString
        let document = store.documentsByPath[path]?.id ?? path
        key = "workspaceReadingPosition.\(workspace).\(document)"
        let initial = max(0, defaults.integer(forKey: key))
        sourceByte = initial
        lastSavedByte = initial
    }

    func record(_ byte: Int) {
        let byte = max(0, byte)
        guard byte != sourceByte else { return }
        sourceByte = byte
        guard saveTask == nil else { return }
        saveTask = Task { @MainActor [weak self] in
            while let self, !Task.isCancelled {
                let pending = self.sourceByte
                try? await Task.sleep(for: .milliseconds(400))
                guard !Task.isCancelled else { return }
                if self.sourceByte == pending {
                    self.save()
                    return
                }
            }
        }
    }

    func save() {
        saveTask?.cancel()
        saveTask = nil
        guard sourceByte != lastSavedByte else { return }
        lastSavedByte = sourceByte
        defaults.set(sourceByte, forKey: key)
    }
}
