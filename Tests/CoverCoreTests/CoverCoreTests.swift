import XCTest
@testable import CoverCore

private final class InMemorySecretStorage: SecretStorage {
    private var store: [String: Data] = [:]

    func read(account: String) -> Data? {
        store[account]
    }

    func write(_ data: Data, account: String) -> Bool {
        store[account] = data
        return true
    }

    func delete(account: String) {
        store.removeValue(forKey: account)
    }
}

final class CoverCoreTests: XCTestCase {
    func testPasscodeSetVerifyAndMismatch() throws {
        let storage = InMemorySecretStorage()
        let store = PasscodeStore(storage: storage)

        XCTAssertFalse(store.hasPasscode)
        XCTAssertThrowsError(try store.setPasscode("12"))
        XCTAssertThrowsError(try store.setPasscode("1234", confirm: "4321"))

        try store.setPasscode("2468", confirm: "2468")
        XCTAssertTrue(store.hasPasscode)
        XCTAssertTrue(store.verify("2468"))
        XCTAssertFalse(store.verify("1111"))

        // Plaintext passcode must not appear in persisted bytes.
        let raw = storage.read(account: "passcode_record_v1") ?? Data()
        XCTAssertFalse(String(decoding: raw, as: UTF8.self).contains("2468"))

        store.clearPasscode()
        XCTAssertFalse(store.hasPasscode)
    }

    func testImmediateRelockOnBackground() {
        let state = CoverLockState()
        let t0 = Date(timeIntervalSince1970: 1_000)

        state.unlock(now: t0)
        XCTAssertTrue(state.isUnlocked)
        XCTAssertFalse(state.isShieldVisible)

        state.handleWillResignActive(now: t0.addingTimeInterval(5))
        XCTAssertTrue(state.isShieldVisible)

        let reopened = state.handleDidBecomeActive(gracePeriodSeconds: 0, now: t0.addingTimeInterval(6))
        XCTAssertFalse(reopened)
        XCTAssertFalse(state.isUnlocked)
        XCTAssertTrue(state.isShieldVisible)
    }

    func testGracePeriodAllowsQuickReturnAndLocksAfterExpiry() {
        let state = CoverLockState()
        let t0 = Date(timeIntervalSince1970: 2_000)
        state.unlock(now: t0)

        state.handleWillResignActive(now: t0.addingTimeInterval(10))
        XCTAssertTrue(state.isShieldVisible)

        let quickReturn = state.handleDidBecomeActive(gracePeriodSeconds: 30, now: t0.addingTimeInterval(25))
        XCTAssertTrue(quickReturn)
        XCTAssertTrue(state.isUnlocked)
        XCTAssertFalse(state.isShieldVisible)

        state.handleWillResignActive(now: t0.addingTimeInterval(40))
        let lateReturn = state.handleDidBecomeActive(gracePeriodSeconds: 30, now: t0.addingTimeInterval(80))
        XCTAssertFalse(lateReturn)
        XCTAssertFalse(state.isUnlocked)
        XCTAssertTrue(state.isShieldVisible)
    }

    func testFailedAttemptLockoutBackoff() {
        let state = CoverLockState(maxAttemptsBeforeLockout: 3, baseLockoutSeconds: 10)
        let t0 = Date(timeIntervalSince1970: 3_000)

        XCTAssertEqual(state.registerFailedAttempt(now: t0), 0)
        XCTAssertEqual(state.registerFailedAttempt(now: t0), 0)
        XCTAssertEqual(state.registerFailedAttempt(now: t0), 10)
        XCTAssertTrue(state.isLockedOut(now: t0.addingTimeInterval(5)))
        XCTAssertFalse(state.isLockedOut(now: t0.addingTimeInterval(11)))

        // Unlock is ignored during lockout.
        state.unlock(now: t0.addingTimeInterval(2))
        XCTAssertFalse(state.isUnlocked)

        // Fourth consecutive failure doubles the cooldown.
        XCTAssertEqual(state.registerFailedAttempt(now: t0.addingTimeInterval(12)), 20)
    }

    func testScanDocumentStoreCRUD() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ClearFolioTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = ScanDocumentStore(baseDirectory: tempDir)
        let sample = Data("%PDF-1.4\n%%EOF".utf8)
        let item = try store.savePDF(data: sample, title: "Lease", pageCount: 2)

        XCTAssertEqual(store.loadAll().count, 1)
        XCTAssertEqual(store.totalByteSize(), Int64(sample.count))
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.fileURL(for: item).path))

        try store.rename(id: item.id, to: "Signed Lease")
        XCTAssertEqual(store.loadAll().first?.title, "Signed Lease")

        try store.delete(id: item.id)
        XCTAssertTrue(store.loadAll().isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.fileURL(for: item).path))
    }
}
