import Foundation
import Observation

@MainActor
@Observable
final class WorkspaceStore {
    var configuration = WorkspaceConfiguration.standard
    var configurationDocument = ConfigurationDocument(configuration: .standard)
    var configurationError: String?
    var configurationRevision: UInt64 = 0
    var isSavingConfiguration = false
    var configurationSource: String?
    private(set) var searchRevision: UInt64 = 0
    var items: [OrgItem] = [] {
        didSet { rebuildDerivedCollections() }
    }
    var journalEntries: [JournalEntry] = [] {
        didSet { rebuildJournalDerivedCollections() }
    }
    /// Edits and storage deltas address documents by path; the sorted array is
    /// a lazily rebuilt projection for views.
    var documentsByPath: [String: WorkspaceDocument] = [:] {
        didSet {
            if !isUpdatingExistingDocumentContents {
                sortedDocuments = nil
                let nextPaths = documentsByPath.keys.sorted()
                if documentPaths != nextPaths {
                    documentPaths = nextPaths
                }
            }
            searchRevision &+= 1
        }
    }
    @ObservationIgnored private var isUpdatingExistingDocumentContents = false
    @ObservationIgnored private var sortedDocuments: [WorkspaceDocument]?
    /// Sorted document paths; only changes when files/folders are added, removed, or renamed.
    private(set) var documentPaths: [String] = []
    var documents: [WorkspaceDocument] {
        get {
            let byPath = documentsByPath // Registers observation.
            if let sortedDocuments { return sortedDocuments }
            let result = byPath.values.sorted { $0.path < $1.path }
            sortedDocuments = result
            return result
        }
        set {
            documentsByPath = Dictionary(newValue.map { ($0.path, $0) }, uniquingKeysWith: { _, last in last })
            storageContentGeneration &+= 1
        }
    }
    var parsedDocuments: [String: ParsedOrgDocument] = [:]
    var selectedDate: Date
    var workspaceName = String(localized: "Org Workspace")
    var workspaceLocation = String(localized: "Workspace is not connected")
    var isStartingWorkspace = true
    var isFolderConnected = false
    var isSynchronizing = false
    var fileSyncError: String?
    var lastFileSync: Date?
    var pendingFileCount: Int { dirtyFilePaths.union(pendingUploadPaths).count }
    var storageConnection: StorageConnection?
    var syncState: WorkspaceSyncState = .idle
    var syncConflicts: [WorkspaceConflict] = []
    var pendingUploadPaths: Set<String> = []
    var hasPendingStorageOperation = false
    var pendingUploadCount: Int { pendingUploadPaths.count }
    var isWorkspaceReady: Bool { isFolderConnected }
    var hasPendingStorageChanges: Bool { !dirtyFilePaths.isEmpty || !pendingUploadPaths.isEmpty || !syncConflicts.isEmpty || hasPendingStorageOperation }
    var fileSaveErrors: [String: String] = [:]
    var pathSyncErrors: [String: String] = [:]
    @ObservationIgnored var isStorageForeground = false
    var externalDocumentRevisions: [String: UInt64] = [:]

    // Derived collections materialized once per `items` / `journalEntries` change.
    // Views read these O(1) snapshots instead of re-filtering and re-sorting
    // on every body evaluation.
    private(set) var agendaItems: [OrgItem] = []
    private(set) var datedItems: [OrgItem] = []
    private(set) var openTodos: [OrgItem] = []
    private(set) var overdueItems: [OrgItem] = []
    private(set) var markedAgendaDays: Set<String> = []
    private(set) var markedJournalDays: Set<String> = []
    private(set) var markedCalendarDays: Set<String> = []
    private(set) var recentJournalEntries: [JournalEntry] = []
    private(set) var pinnedDocumentIDSet: Set<String> = []
    /// Lazily filled per-day & per-view projections; cleared on rebuild.
    @ObservationIgnored var itemsByDayCache: [String: [OrgItem]] = [:]
    @ObservationIgnored var journalByDayCache: [String: [JournalEntry]] = [:]
    @ObservationIgnored var parsedRepeatersByItemID: [UUID: OrgRepeater] = [:]
    @ObservationIgnored var statusGroupsCache: [String: [OrgItem]] = [:]
    @ObservationIgnored var groupedTodosCache: [(String, [OrgItem])]?
    @ObservationIgnored var groupedOverdueCache: [(Date, [OrgItem])]?
    @ObservationIgnored var upcomingDeadlinesCache: (dayKey: String, items: [OrgItem])?
    @ObservationIgnored var itemIndicesByID: [UUID: Int] = [:]
    var operationError: String?
    var workspaceFileSessionID = UUID()
    var isPerformingFileAction = false
    var fileActionError: String?
    var fileUndo: WorkspaceFileUndo?
    var recentlyDeleted: [WorkspaceTrashEntry] = []
    var pinnedDocumentIDs: [String] = [] {
        didSet { pinnedDocumentIDSet = Set(pinnedDocumentIDs) }
    }
    var recentDocumentIDs: [String] = []
    var reminderStatus = String(localized: "Off")
    var reminderPermissionDenied = false
    @ObservationIgnored let reminderScheduler = OrgReminderScheduler()

    @ObservationIgnored var localStore: LocalStore?
    @ObservationIgnored var connectionDefaults: UserDefaults = .standard
    @ObservationIgnored var isChangingStorage = false
    @ObservationIgnored var syncEngine: SyncEngine?
    @ObservationIgnored var storageObservationTask: Task<Void, Never>?
    @ObservationIgnored var syncStatusTask: Task<Void, Never>?
    @ObservationIgnored var persistenceTask: Task<Void, Never>?
    @ObservationIgnored var folderMonitor: WorkspaceFolderMonitor?
    var syncRetryAt: Date?
    @ObservationIgnored var storageContentGeneration: UInt64 = 0
    @ObservationIgnored var appliedStorageRevision: UInt64 = 0
    @ObservationIgnored var storageCacheDirectory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Workspace Storage", isDirectory: true)
    @ObservationIgnored var folderAccessURL: URL?
    @ObservationIgnored var persistedBlobs: [String: String] = [:]
    /// Baselines of documents removed by storage while an editor may still save.
    @ObservationIgnored var retiredBlobs: [String: String] = [:]
    var dirtyFilePaths: Set<String> = []
    @ObservationIgnored var fileSaveTask: Task<Void, Never>?
    @ObservationIgnored var hasStarted = false

    // Internal state shared by the indexing and editing extensions.
    @ObservationIgnored var indexService = OrgIndexService()
    @ObservationIgnored var parseTask: Task<Void, Never>?
    @ObservationIgnored var parseGeneration: UInt64 = 0
    @ObservationIgnored var pendingDirtyPaths: Set<String> = []

    init(
        documents: [WorkspaceDocument] = [],
        selectedDate: Date = .now
    ) {
        self.selectedDate = selectedDate.startOfDay
        self.documents = documents
    }

    func setDocument(_ document: WorkspaceDocument, contents: String) {
        var updated = document
        updated.contents = contents
        let existing = documentsByPath[document.path]
        let sameMetadata = existing != nil
            && existing?.kind == updated.kind
            && existing?.title == updated.title
            && existing?.fileID == updated.fileID
        if sameMetadata, var cached = sortedDocuments {
            // Binary search for the existing path to update in place without O(D log D) re-sort.
            var low = 0
            var high = cached.count
            while low < high {
                let mid = (low + high) / 2
                if cached[mid].path < updated.path { low = mid + 1 } else { high = mid }
            }
            if low < cached.count, cached[low].path == updated.path {
                cached[low] = updated
                sortedDocuments = cached
                isUpdatingExistingDocumentContents = true
                documentsByPath[document.path] = updated
                isUpdatingExistingDocumentContents = false
                storageContentGeneration &+= 1
                return
            }
        }
        documentsByPath[document.path] = updated
        storageContentGeneration &+= 1
    }

    /// Rebuilds the materialized derived collections. Called from the `items`
    /// observer and configuration updates, so every mutation path (index
    /// publishing, edits, moves, sync) refreshes them exactly once.
    func rebuildDerivedCollections() {
        let agendaItems = items.filter { configuration.agenda.includes($0.source.file) }
        self.agendaItems = agendaItems
        let nextDated = agendaItems
            .filter { $0.agendaDate != nil && $0.isOpen }
            .sorted { $0.agendaDate! < $1.agendaDate! }
        datedItems = nextDated
        openTodos = agendaItems
            .filter { $0.isOpen && $0.agendaDate == nil && $0.hasWorkflowState }
            .sorted { lhs, rhs in
                if lhs.priority != rhs.priority { return lhs.priority.rawValue < rhs.priority.rawValue }
                return lhs.title < rhs.title
            }
        let calendar = Calendar.autoupdatingCurrent
        let todayStart = calendar.startOfDay(for: Date())
        overdueItems = nextDated.filter { item in
            guard item.hasWorkflowState, let date = item.agendaDate else { return false }
            return calendar.startOfDay(for: date) < todayStart
        }
        var agendaDays = Set<String>()
        var repeaters: [UUID: OrgRepeater] = [:]
        for item in nextDated {
            if let scheduled = item.scheduled { agendaDays.insert(scheduled.orgendaDayKey(in: calendar)) }
            if let deadline = item.deadline { agendaDays.insert(deadline.orgendaDayKey(in: calendar)) }
            if let event = item.eventDate { agendaDays.insert(event.orgendaDayKey(in: calendar)) }
            if let recurrence = item.recurrence, let repeater = OrgRepeater(recurrence) {
                repeaters[item.id] = repeater
            }
        }
        markedAgendaDays = agendaDays
        markedCalendarDays = agendaDays.union(markedJournalDays)
        parsedRepeatersByItemID = repeaters
        itemIndicesByID = Dictionary(
            items.enumerated().map { ($0.element.id, $0.offset) },
            uniquingKeysWith: { first, _ in first }
        )
        itemsByDayCache.removeAll()
        statusGroupsCache.removeAll()
        groupedTodosCache = nil
        groupedOverdueCache = nil
        upcomingDeadlinesCache = nil
        searchRevision &+= 1
    }

    private func rebuildJournalDerivedCollections() {
        let calendar = Calendar.autoupdatingCurrent
        var days = Set<String>()
        days.reserveCapacity(journalEntries.count)
        // Maintain top-3 most recent entries in O(J) without sorting the full array.
        var top3: [JournalEntry] = []
        top3.reserveCapacity(4)
        for entry in journalEntries {
            days.insert(entry.date.orgendaDayKey(in: calendar))
            if top3.count < 3 || entry.date > top3.last!.date {
                let insertAt = top3.firstIndex { entry.date > $0.date } ?? top3.endIndex
                top3.insert(entry, at: insertAt)
                if top3.count > 3 { top3.removeLast() }
            }
        }
        markedJournalDays = days
        markedCalendarDays = markedAgendaDays.union(days)
        recentJournalEntries = top3
        journalByDayCache.removeAll()
        searchRevision &+= 1
    }

}
