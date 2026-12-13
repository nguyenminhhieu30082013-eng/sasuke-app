import Dispatch
import Foundation

enum FileBrowserSortOrder: String, CaseIterable, Identifiable {
    static let storageKey = "browser.sort.order"

    case nameAscending
    case nameDescending
    case sizeDescending
    case sizeAscending
    case newestFirst
    case oldestFirst

    var id: String { rawValue }

    var localizationKey: String {
        switch self {
        case .nameAscending: return "browser.sort_name_ascending"
        case .nameDescending: return "browser.sort_name_descending"
        case .sizeDescending: return "browser.sort_size_descending"
        case .sizeAscending: return "browser.sort_size_ascending"
        case .newestFirst: return "browser.sort_newest"
        case .oldestFirst: return "browser.sort_oldest"
        }
    }

    var systemImage: String {
        switch self {
        case .nameAscending: return "textformat.abc"
        case .nameDescending: return "textformat.abc.dottedunderline"
        case .sizeDescending: return "arrow.down"
        case .sizeAscending: return "arrow.up"
        case .newestFirst: return "clock.arrow.circlepath"
        case .oldestFirst: return "clock"
        }
    }
}

enum FileBrowserSortPolicy {
    static func sorted<Record>(
        _ records: [Record],
        order: FileBrowserSortOrder,
        name: KeyPath<Record, String>,
        isDirectory: KeyPath<Record, Bool>,
        size: KeyPath<Record, Int64>,
        modifiedAt: KeyPath<Record, Date?>
    ) -> [Record] {
        records.sorted { left, right in
            let leftIsDirectory = left[keyPath: isDirectory]
            let rightIsDirectory = right[keyPath: isDirectory]
            if leftIsDirectory != rightIsDirectory {
                return leftIsDirectory
            }

            let leftName = left[keyPath: name]
            let rightName = right[keyPath: name]
            // caseInsensitiveCompare avoids ICU locale work on every
            // comparison. Directory rows can hold thousands of Free Fire
            // cache files and this sort runs after each summary batch.
            let nameOrder = leftName == rightName
                ? ComparisonResult.orderedSame
                : leftName.caseInsensitiveCompare(rightName)

            switch order {
            case .nameAscending:
                return nameOrder == .orderedAscending
            case .nameDescending:
                return nameOrder == .orderedDescending
            case .sizeDescending, .sizeAscending:
                let leftSize = left[keyPath: size]
                let rightSize = right[keyPath: size]
                let leftKnown = leftSize >= 0
                let rightKnown = rightSize >= 0
                if leftKnown != rightKnown { return leftKnown }
                if leftSize != rightSize {
                    return order == .sizeDescending
                        ? leftSize > rightSize
                        : leftSize < rightSize
                }
            case .newestFirst, .oldestFirst:
                let leftDate = left[keyPath: modifiedAt]
                let rightDate = right[keyPath: modifiedAt]
                if leftDate == nil, rightDate != nil { return false }
                if leftDate != nil, rightDate == nil { return true }
                if let leftDate, let rightDate, leftDate != rightDate {
                    return order == .newestFirst
                        ? leftDate > rightDate
                        : leftDate < rightDate
                }
            }

            return nameOrder == .orderedAscending
        }
    }
}

struct FileBrowserDirectorySummary: Equatable {
    let byteCount: Int64
    let childCount: Int
    let isPartial: Bool

    init(byteCount: Int64, childCount: Int, isPartial: Bool = false) {
        self.byteCount = byteCount
        self.childCount = childCount
        self.isPartial = isPartial
    }
}

private enum FileBrowserMetadataError: Error {
    case cancelled
}

enum FileBrowserMetadataScanner {
    private static let maximumScannedItems = 3_000
    private static let maximumDepth = 6
    private static let maximumDuration: TimeInterval = 0.20
    private static let cancellationCheckMask = 63

    /// Bounded recursive size scan. Free Fire's Library/Caches can contain
    /// hundreds of thousands of entries; walking all of it for a row subtitle
    /// made folder navigation slow and could stack several scans when the user
    /// navigated quickly. After the cap the summary is marked partial and the
    /// UI shows "—" instead of claiming an exact size.
    static func directorySummary(
        at directory: URL,
        fileManager: FileManager = .default,
        shouldStop: () -> Bool = { false }
    ) throws -> FileBrowserDirectorySummary {
        if shouldStop() { throw FileBrowserMetadataError.cancelled }

        let startedAt = DispatchTime.now().uptimeNanoseconds
        let rootValues = try directory.resourceValues(
            forKeys: [.isDirectoryKey, .isSymbolicLinkKey]
        )
        guard rootValues.isDirectory == true, rootValues.isSymbolicLink != true else {
            throw CocoaError(.fileReadInvalidFileName)
        }

        let childCount = try fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil
        ).count
        let keys: [URLResourceKey] = [
            .isDirectoryKey,
            .isRegularFileKey,
            .isSymbolicLinkKey,
            .fileSizeKey
        ]
        guard let enumerator = fileManager.enumerator(
            at: directory,
            includingPropertiesForKeys: keys,
            options: [],
            errorHandler: { _, _ in true }
        ) else {
            return FileBrowserDirectorySummary(
                byteCount: 0,
                childCount: childCount,
                isPartial: true
            )
        }

        var byteCount: Int64 = 0
        var scannedItems = 0
        var isPartial = false
        let deadline = startedAt + UInt64(maximumDuration * 1_000_000_000)
        if shouldStop() || DispatchTime.now().uptimeNanoseconds >= deadline {
            return FileBrowserDirectorySummary(
                byteCount: 0,
                childCount: childCount,
                isPartial: true
            )
        }
        for case let itemURL as URL in enumerator {
            if scannedItems >= maximumScannedItems {
                isPartial = true
                break
            }
            scannedItems += 1
            if (scannedItems & cancellationCheckMask) == 0 {
                if shouldStop() || DispatchTime.now().uptimeNanoseconds >= deadline {
                    isPartial = true
                    break
                }
            }
            if enumerator.level > maximumDepth {
                isPartial = true
                enumerator.skipDescendants()
                continue
            }
            guard let values = try? itemURL.resourceValues(forKeys: Set(keys)) else {
                isPartial = true
                continue
            }
            if values.isSymbolicLink == true {
                if values.isDirectory == true { enumerator.skipDescendants() }
                continue
            }
            guard values.isRegularFile == true else { continue }
            let itemSize = Int64(max(0, values.fileSize ?? 0))
            let (sum, overflow) = byteCount.addingReportingOverflow(itemSize)
            byteCount = overflow ? Int64.max : sum
        }

        return FileBrowserDirectorySummary(
            byteCount: byteCount,
            childCount: childCount,
            isPartial: isPartial
        )
    }
}
