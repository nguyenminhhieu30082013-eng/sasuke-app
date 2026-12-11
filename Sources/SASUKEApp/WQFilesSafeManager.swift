import Foundation
import Darwin

// MARK: - Error Type

public enum WQAccessError: LocalizedError, Equatable {
    case operationFailed(String)
    case cancelled
    case fullScanDeclined

    public var errorDescription: String? {
        switch self {
        case .operationFailed(let message):
            return message
        case .cancelled:
            return "Thao tác đã bị hủy."
        case .fullScanDeclined:
            return "Quét toàn bộ chưa được xác nhận."
        }
    }
}

// MARK: - Swift Mirror Types for C Enums & Structs

public enum WQSwiftTreeCountState: Int, Sendable {
    case exact = 0
    case limited = 1
    case unreadable = 2

    public init(cValue: WQTreeCountState) {
        self = WQSwiftTreeCountState(rawValue: cValue.rawValue) ?? .unreadable
    }
}

public struct WQSwiftTreeCount: Equatable, Sendable {
    public var regular: UInt
    public var other: UInt
    public var bytes: UInt64
    public var state: WQSwiftTreeCountState

    public init(
        regular: UInt = 0,
        other: UInt = 0,
        bytes: UInt64 = 0,
        state: WQSwiftTreeCountState = .exact
    ) {
        self.regular = regular
        self.other = other
        self.bytes = bytes
        self.state = state
    }

    public init(cStruct: WQTreeCount) {
        self.regular = cStruct.regular
        self.other = cStruct.other
        self.bytes = cStruct.bytes
        self.state = WQSwiftTreeCountState(cValue: cStruct.state)
    }
}

public enum WQSwiftMeasureResult: Int, Sendable {
    case missing = 0
    case known = 1
    case limited = 2
    case cancelled = 3

    public init(cValue: WQMeasureResult) {
        self = WQSwiftMeasureResult(rawValue: cValue.rawValue) ?? .limited
    }
}

public typealias WQFileVersion = [String: NSNumber]
public typealias WQItemIdentity = [String: NSNumber]

// MARK: - Complete & Faithful Swift Wrapper for WQAccess.h

public enum WQAccess {

    // MARK: Internal Bridge Helpers

    private static func executeBool(
        defaultError: String,
        _ call: (AutoreleasingUnsafeMutablePointer<NSString?>?) -> Bool
    ) throws {
        var errorMessage: NSString?
        let ok = call(&errorMessage)
        if !ok {
            throw WQAccessError.operationFailed((errorMessage as String?) ?? defaultError)
        }
    }

    private static func executeValue<Value>(
        defaultError: String,
        _ call: (AutoreleasingUnsafeMutablePointer<NSString?>?) -> Value?
    ) throws -> Value {
        var errorMessage: NSString?
        guard let result = call(&errorMessage) else {
            throw WQAccessError.operationFailed((errorMessage as String?) ?? defaultError)
        }
        return result
    }

    // MARK: Logging & App Group

    public static func log(_ format: String, _ args: CVarArg...) {
        withVaList(args) { vaList in
            // Gọi wq_log trực tiếp với format an toàn
            let formatted = NSString(format: format, arguments: vaList) as String
            wq_log("%@", formatted)
        }
    }

    public static func logText() -> String {
        wq_log_text()
    }

    public static func appGroup() -> String? {
        wq_app_group()
    }

    // MARK: Sandbox & Cache

    @discardableResult
    public static func grant(path: String) -> Bool {
        wq_grant(path)
    }

    public static func resetAccessCache() throws {
        try executeBool(defaultError: "Không thể đặt lại bộ nhớ đệm quyền truy cập.") { errPtr in
            wq_reset_access_cache(errPtr)
        }
    }

    // MARK: Directory Listing & Reading

    public static func list(dir: String) throws -> [String] {
        try executeValue(defaultError: "Không thể liệt kê thư mục '\(dir)'.") { errPtr in
            wq_list(dir, errPtr)
        }
    }

    public static func read(path: String, maxBytes: UInt = 0) throws -> Data {
        try executeValue(defaultError: "Không thể đọc file '\(path)'.") { errPtr in
            wq_read(path, maxBytes, errPtr)
        }
    }

    public static func fileVersion(path: String) -> WQFileVersion? {
        wq_file_version(path)
    }

    public static func readRange(path: String, offset: UInt64, length: UInt) throws -> Data {
        try executeValue(defaultError: "Không thể đọc vùng dữ liệu tại offset \(offset) của '\(path)'.") { errPtr in
            wq_read_range(path, offset, length, errPtr)
        }
    }

    // MARK: In-Memory Write & Patch

    public static func write(path: String, data: Data) throws {
        try executeBool(defaultError: "Không thể ghi file '\(path)'.") { errPtr in
            wq_write(path, data, errPtr)
        }
    }

    public static func writeIfUnchanged(
        path: String,
        data: Data,
        expected: WQFileVersion?
    ) throws {
        try executeBool(defaultError: "Không thể ghi file '\(path)' do phiên bản không khớp hoặc bị từ chối.") { errPtr in
            wq_write_if_unchanged(path, data, expected, errPtr)
        }
    }

    @discardableResult
    public static func writeIfUnchangedGetVersion(
        path: String,
        data: Data,
        expected: WQFileVersion?
    ) throws -> WQFileVersion? {
        var savedSnapshot: NSDictionary?
        var errorMessage: NSString?
        let ok = withUnsafeMutablePointer(to: &savedSnapshot) { ptr in
            let bridged = AutoreleasingUnsafeMutablePointer<NSDictionary?>(ptr)
            return wq_write_if_unchanged_get_version(path, data, expected, bridged, &errorMessage)
        }
        if !ok {
            throw WQAccessError.operationFailed((errorMessage as String?) ?? "Không thể ghi và lấy phiên bản mới của '\(path)'.")
        }
        return savedSnapshot as? WQFileVersion
    }

    public static func patch(path: String, runs: [NSNumber: Data]) throws {
        try executeBool(defaultError: "Không thể ghi đè từng đoạn (patch) file '\(path)'.") { errPtr in
            wq_patch(path, runs, errPtr)
        }
    }

    public static func patchIfUnchanged(
        path: String,
        runs: [NSNumber: Data],
        expected: WQFileVersion?
    ) throws {
        try executeBool(defaultError: "Không thể patch file '\(path)' do phiên bản không khớp hoặc bị từ chối.") { errPtr in
            wq_patch_if_unchanged(path, runs, expected, errPtr)
        }
    }

    @discardableResult
    public static func patchIfUnchangedGetVersion(
        path: String,
        runs: [NSNumber: Data],
        expected: WQFileVersion?
    ) throws -> WQFileVersion? {
        var savedSnapshot: NSDictionary?
        var errorMessage: NSString?
        let ok = withUnsafeMutablePointer(to: &savedSnapshot) { ptr in
            let bridged = AutoreleasingUnsafeMutablePointer<NSDictionary?>(ptr)
            return wq_patch_if_unchanged_get_version(path, runs, expected, bridged, &errorMessage)
        }
        if !ok {
            throw WQAccessError.operationFailed((errorMessage as String?) ?? "Không thể patch và lấy phiên bản mới của '\(path)'.")
        }
        return savedSnapshot as? WQFileVersion
    }

    // MARK: Streaming File Operations & Backups

    public static func writeFromFile(path: String, source: String) throws {
        try executeBool(defaultError: "Không thể ghi stream từ '\(source)' tới '\(path)'.") { errPtr in
            wq_write_from_file(path, source, errPtr)
        }
    }

    public static func writeFromFileIfUnchanged(
        path: String,
        source: String,
        expected: WQFileVersion
    ) throws {
        try executeBool(defaultError: "Không thể ghi stream có kiểm tra phiên bản tới '\(path)'.") { errPtr in
            wq_write_from_file_if_unchanged(path, source, expected, errPtr)
        }
    }

    @discardableResult
    public static func writeFromFileWithBackup(path: String, source: String) throws -> String? {
        var unit: NSString?
        var errorMessage: NSString?
        let ok = wq_write_from_file_with_backup(path, source, &unit, &errorMessage)
        if !ok {
            throw WQAccessError.operationFailed((errorMessage as String?) ?? "Không thể ghi stream kèm backup tới '\(path)'.")
        }
        return unit as String?
    }

    @discardableResult
    public static func backupLocalCopy(
        originalPath: String,
        source: String,
        backupUnit: inout String?
    ) throws -> String? {
        var unitRef: NSString? = backupUnit as NSString?
        var errorMessage: NSString?
        let ok = withUnsafeMutablePointer(to: &unitRef) { ptr in
            let bridged = AutoreleasingUnsafeMutablePointer<NSString?>(ptr)
            return wq_backup_local_copy(originalPath, source, bridged, &errorMessage)
        }
        if !ok {
            throw WQAccessError.operationFailed((errorMessage as String?) ?? "Không thể lưu bản sao cục bộ vào backup.")
        }
        let resolvedUnit = unitRef as String?
        backupUnit = resolvedUnit
        return resolvedUnit
    }

    public static func createFileFrom(path: String, source: String) throws {
        try executeBool(defaultError: "Không thể tạo file '\(path)' từ '\(source)'.") { errPtr in
            wq_create_file_from(path, source, errPtr)
        }
    }

    /// Trả về `true` nếu đã thay thế regular file tại `path`;
    /// trả về `false` nếu `path` không có regular file (không tồn tại / thư mục / link) và không có lỗi.
    public static func replaceFileFrom(path: String, source: String) throws -> Bool {
        var replaceable: ObjCBool = false
        var errorMessage: NSString?
        let ok = wq_replace_file_from(path, source, &replaceable, &errorMessage)
        if !ok {
            if let errorMessage {
                throw WQAccessError.operationFailed(errorMessage as String)
            }
            if !replaceable.boolValue {
                return false
            }
            throw WQAccessError.operationFailed("Không thể thay thế file '\(path)'.")
        }
        return replaceable.boolValue
    }

    public static func copyToLocal(path: String, dest: String) throws {
        try executeBool(defaultError: "Không thể sao chép '\(path)' sang đích cục bộ '\(dest)'.") { errPtr in
            wq_copy_to_local(path, dest, errPtr)
        }
    }

    // MARK: Permissions, Stat & Identity

    public static func permissionHint(path: String, forWriting: Bool) -> String? {
        wq_permission_hint(path, forWriting)
    }

    public static func statReadable(_ st: stat) -> Bool {
        var copy = st
        return withUnsafePointer(to: &copy) { ptr in
            wq_stat_readable(ptr)
        }
    }

    public static func itemIdentity(path: String) -> WQItemIdentity? {
        wq_item_identity(path)
    }

    public static func identity(for st: stat) -> WQItemIdentity {
        var copy = st
        return withUnsafePointer(to: &copy) { ptr in
            wq_identity_for_stat(ptr)
        }
    }

    public static func openForReading(path: String) -> Int32 {
        wq_open_for_reading(path)
    }

    public static func statItem(path: String) -> stat? {
        var st = stat()
        return wq_stat(path, &st) ? st : nil
    }

    // MARK: File & Directory Creation

    public static func createFile(path: String, data: Data) throws {
        try executeBool(defaultError: "Không thể tạo file '\(path)'.") { errPtr in
            wq_create_file(path, data, errPtr)
        }
    }

    public static func createDir(path: String) throws {
        try executeBool(defaultError: "Không thể tạo thư mục '\(path)'.") { errPtr in
            wq_create_dir(path, errPtr)
        }
    }

    // MARK: SQLite Companion Family Helpers

    public static func sqliteFamilyBase(name: String) -> String {
        wq_sqlite_family_base(name)
    }

    public static func sqliteIsCompanion(name: String) -> Bool {
        wq_sqlite_is_companion(name)
    }

    public static func sqliteFamilyOrder(paths: [String]) -> [Int] {
        wq_sqlite_family_order(paths).map { $0.intValue }
    }

    public static func sqliteFamilyLockedMember(path: String) -> String? {
        wq_sqlite_family_locked_member(path)
    }

    public static func sqliteFamilyRefusalText(name: String, lockedName: String?) -> String? {
        wq_sqlite_family_refusal_text(name, lockedName)
    }

    public static func sqliteFamilyRefusal(path: String) -> String? {
        wq_sqlite_family_refusal(path)
    }

    public static func sqliteFamilyPendingRefusal(path: String) -> String? {
        wq_sqlite_family_pending_refusal(path)
    }

    public static func sqliteFamilySkippedText(failedName: String) -> String {
        wq_sqlite_family_skipped_text(failedName)
    }

    // MARK: Delete, Move, Rename & Chmod

    public static func delete(path: String) throws {
        try executeBool(defaultError: "Không thể xóa '\(path)'.") { errPtr in
            wq_delete(path, errPtr)
        }
    }

    public static func deleteExpecting(path: String, identity: WQItemIdentity?) throws {
        try executeBool(defaultError: "Không thể xóa '\(path)' do đối tượng đã thay đổi hoặc bị từ chối.") { errPtr in
            wq_delete_expecting(path, identity, errPtr)
        }
    }

    public struct DeleteTreeResult: Sendable {
        public let deleted: UInt
        public let backupUnit: String?
    }

    @discardableResult
    public static func deleteTree(
        path: String,
        identity: WQItemIdentity? = nil,
        cancelled: (() -> Bool)? = nil,
        progress: ((UInt) -> Void)? = nil
    ) throws -> DeleteTreeResult {
        var deletedCount: UInt = 0
        var unit: NSString?
        var errorMessage: NSString?

        let ok: Bool
        if let identity {
            ok = wq_delete_tree_expecting(
                path,
                identity,
                cancelled,
                progress,
                &deletedCount,
                &unit,
                &errorMessage
            )
        } else {
            ok = wq_delete_tree(
                path,
                cancelled,
                progress,
                &deletedCount,
                &unit,
                &errorMessage
            )
        }

        if !ok {
            throw WQAccessError.operationFailed((errorMessage as String?) ?? "Không thể xóa cây thư mục '\(path)'.")
        }

        return DeleteTreeResult(
            deleted: deletedCount,
            backupUnit: unit as String?
        )
    }

    public static func isProtectedFolder(path: String) -> Bool {
        wq_is_protected_folder(path)
    }

    public static func treeCount(path: String, limit: UInt) -> WQSwiftTreeCount {
        WQSwiftTreeCount(cStruct: wq_tree_count(path, limit))
    }

    public static func backupUnitDeletable(path: String) -> Bool {
        wq_backup_unit_deletable(path)
    }

    public static func deleteBackup(path: String) throws {
        try executeBool(defaultError: "Không thể xóa backup '\(path)'.") { errPtr in
            wq_delete_backup(path, errPtr)
        }
    }

    public static func rename(
        path: String,
        newName: String,
        identity: WQItemIdentity? = nil
    ) throws {
        try executeBool(defaultError: "Không thể đổi tên '\(path)' thành '\(newName)'.") { errPtr in
            if let identity {
                return wq_rename_expecting(path, newName, identity, errPtr)
            } else {
                return wq_rename(path, newName, errPtr)
            }
        }
    }

    public static func chmodExpecting(
        path: String,
        mode: mode_t,
        identity: WQItemIdentity?
    ) throws {
        try executeBool(defaultError: "Không thể đổi quyền (chmod) cho '\(path)'.") { errPtr in
            wq_chmod_expecting(path, mode, identity, errPtr)
        }
    }

    public static func move(
        path: String,
        destDir: String,
        identity: WQItemIdentity? = nil
    ) throws {
        try executeBool(defaultError: "Không thể di chuyển '\(path)' tới '\(destDir)'.") { errPtr in
            if let identity {
                return wq_move_expecting(path, destDir, identity, errPtr)
            } else {
                return wq_move(path, destDir, errPtr)
            }
        }
    }

    public static func moveSetMemberExpecting(
        path: String,
        destDir: String,
        identity: WQItemIdentity?
    ) throws {
        try executeBool(defaultError: "Không thể di chuyển thành viên tập SQLite '\(path)' tới '\(destDir)'.") { errPtr in
            wq_move_set_member_expecting(path, destDir, identity, errPtr)
        }
    }

    // MARK: Enumeration, Measuring, Purging & Copying

    public static func enumerateInvalidate() {
        wq_enumerate_invalidate()
    }

    public static func systemAreasReachable() -> Bool {
        wq_system_areas_reachable()
    }

    public static func enumerate(
        dir: String,
        maxInode: Int64 = 0,
        cancellation: WQScanCancellation? = nil,
        progress: ((Int64, Int64, UInt) -> Void)? = nil
    ) throws -> [String] {
        if cancellation?.isCancelled == true {
            throw WQAccessError.cancelled
        }
        guard let items = wq_enumerate(dir, maxInode, cancellation, progress) else {
            if cancellation?.isCancelled == true {
                throw WQAccessError.cancelled
            }
            if wq_full_scan_was_declined() {
                throw WQAccessError.fullScanDeclined
            }
            throw WQAccessError.operationFailed("Không thể liệt kê inode cho '\(dir)'.")
        }
        return items
    }

    public struct MeasureOutput: Sendable {
        public let result: WQSwiftMeasureResult
        public let bytes: UInt64
    }

    public static func measureTree(
        dir: String,
        cancellation: WQScanCancellation? = nil
    ) -> MeasureOutput {
        var totalBytes: UInt64 = 0
        let rawResult = wq_measure_tree(dir, cancellation, &totalBytes)
        return MeasureOutput(
            result: WQSwiftMeasureResult(cValue: rawResult),
            bytes: totalBytes
        )
    }

    public static func purgeContents(
        dir: String,
        cancellable: Bool = false,
        cancellation: WQScanCancellation? = nil
    ) throws -> UInt64 {
        var freedBytes: UInt64 = 0
        let ok: Bool
        if cancellable {
            ok = wq_purge_contents_cancellable(dir, &freedBytes, cancellation)
        } else {
            ok = wq_purge_contents(dir, &freedBytes)
        }
        if !ok {
            if cancellation?.isCancelled == true {
                throw WQAccessError.cancelled
            }
            throw WQAccessError.operationFailed("Không thể dọn dẹp nội dung trong '\(dir)'.")
        }
        return freedBytes
    }

    public static func purgeContentsExpecting(
        dir: String,
        device: dev_t,
        inode: ino_t,
        cancellation: WQScanCancellation? = nil
    ) throws -> UInt64 {
        var freedBytes: UInt64 = 0
        let ok = wq_purge_contents_expecting(dir, device, inode, &freedBytes, cancellation)
        if !ok {
            if cancellation?.isCancelled == true {
                throw WQAccessError.cancelled
            }
            throw WQAccessError.operationFailed("Không thể dọn dẹp nội dung trong '\(dir)' (đối tượng không khớp hoặc bị từ chối).")
        }
        return freedBytes
    }

    public static func purgeContentsKeepingMetadata(dir: String) throws -> UInt64 {
        var freedBytes: UInt64 = 0
        try executeBool(defaultError: "Không thể dọn dẹp nội dung giữ metadata trong '\(dir)'.") { errPtr in
            _ = errPtr
            return wq_purge_contents_keeping_metadata(dir, &freedBytes)
        }
        return freedBytes
    }

    public static func copyContents(srcDir: String, dstDir: String) throws {
        try executeBool(defaultError: "Không thể sao chép nội dung từ '\(srcDir)' sang '\(dstDir)'.") { errPtr in
            wq_copy_contents(srcDir, dstDir, errPtr)
        }
    }

    public static func copyTreeNew(
        srcDir: String,
        dstDir: String,
        cancelled: (() -> Bool)? = nil
    ) throws {
        try executeBool(defaultError: "Không thể sao chép cây thư mục mới từ '\(srcDir)' sang '\(dstDir)'.") { errPtr in
            wq_copy_tree_new(srcDir, dstDir, cancelled, errPtr)
        }
    }

    // MARK: Container Labels, Full Scan Hooks & Resolvers

    public static func containerLabel(dir: String) -> String? {
        wq_container_label(dir)
    }

    public static func setFullScanUI(
        confirm: (@convention(c) (NSString?, Int64, Double) -> ObjCBool)?,
        progress: (@convention(c) (Int64, Int64, ObjCBool) -> Void)?
    ) {
        wq_set_full_scan_ui(confirm, progress)
    }

    public static func fullScanStop() {
        wq_full_scan_stop()
    }

    public static func fullScanWasDeclined() -> Bool {
        wq_full_scan_was_declined()
    }

    public static func setContainerListProvider(
        _ provider: (@convention(c) (NSString?) -> NSArray?)?
    ) {
        wq_set_container_list_provider(provider)
    }

    public static func setContainerLabelResolver(
        _ resolver: (@convention(c) (NSString?) -> NSString?)?
    ) {
        wq_set_container_label_resolver(resolver)
    }

    public static func setGroupLabelResolver(
        _ resolver: (@convention(c) (NSString?) -> NSString?)?
    ) {
        wq_set_group_label_resolver(resolver)
    }

    // MARK: Backup Paths & Storage Checks

    public static func backupRoot() -> String {
        wq_backup_root()
    }

    public static func appBackupRoot() -> String {
        wq_app_backup_root()
    }

    public static func isBackupStoragePath(_ path: String) -> Bool {
        wq_is_backup_storage_path(path)
    }

    public static func backupOriginalPath(_ backupPath: String) -> String? {
        wq_backup_original_path(backupPath)
    }

    // MARK: Resumable Measurement & Cooperative Scan Pause

    public static func measureTreeResumable(
        dir: String,
        scope: String,
        taskID: String,
        cancellation: WQScanCancellation? = nil,
        performIO: @escaping (@escaping () -> Void) -> Void
    ) -> MeasureOutput {
        var totalBytes: UInt64 = 0
        let rawResult = wq_measure_tree_resumable(
            dir,
            scope,
            taskID,
            cancellation,
            &totalBytes,
            performIO
        )
        return MeasureOutput(
            result: WQSwiftMeasureResult(cValue: rawResult),
            bytes: totalBytes
        )
    }

    public static func setScanPaused(_ paused: Bool) {
        wq_scan_set_paused(paused)
    }

    @discardableResult
    public static func scanWait(cancellation: WQScanCancellation? = nil) -> Bool {
        wq_scan_wait(cancellation)
    }
}
