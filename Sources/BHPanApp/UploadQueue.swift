import Foundation
import BHPanCore

enum TransferHistoryFilter: String, CaseIterable, Identifiable {
    case all, done, failed, cancelled

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return L10n.t("全部", "All")
        case .done: return L10n.t("成功", "Done")
        case .failed: return L10n.t("失败", "Failed")
        case .cancelled: return L10n.t("已取消", "Cancelled")
        }
    }

    func matches(_ record: TransferRecord) -> Bool {
        switch self {
        case .all: return true
        case .done: return record.ok == true && record.cancelled != true
        case .failed: return record.ok != true && record.cancelled != true
        case .cancelled: return record.cancelled == true
        }
    }
}

enum UploadItemState: Equatable {
    case waiting
    case uploading
    case done
    case failed(String)
    case cancelled

    var isFinished: Bool {
        switch self {
        case .done, .failed, .cancelled: return true
        case .waiting, .uploading: return false
        }
    }
}

struct UploadQueueItem: Identifiable, Equatable {
    let id: UUID
    var url: URL
    var name: String
    var isDirectory: Bool
    var size: Int64
    var targetDocid: String?
    var preferredName: String?
    var state: UploadItemState = .waiting
    var bytesDone: Int64 = 0
    var transferID: String?
    var docid: String?

    init(id: UUID = UUID(), url: URL, name: String, isDirectory: Bool, size: Int64,
         targetDocid: String? = nil, preferredName: String? = nil) {
        self.id = id
        self.url = url
        self.name = name
        self.isDirectory = isDirectory
        self.size = size
        self.targetDocid = targetDocid
        self.preferredName = preferredName
    }
}

enum ConflictActionKind: String {
    case deleteCopy
    case replaceOriginal
}

struct PendingConflictAction: Equatable, Identifiable {
    var record: FinderItemRecord
    var kind: ConflictActionKind

    var id: String { record.id + kind.rawValue }
}

struct DiagnosticResult: Identifiable, Equatable {
    let id = UUID()
    var title: String
    var ok: Bool
    var detail: String
    var date = Date()
}

/// Thread-safe per-item pause flag shared with the uploader's cancellation checks.
final class UploadPauseFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var paused = false

    var isPaused: Bool {
        lock.lock(); defer { lock.unlock() }
        return paused
    }

    func pause() {
        lock.lock(); paused = true; lock.unlock()
    }

    func resume() {
        lock.lock(); paused = false; lock.unlock()
    }
}
