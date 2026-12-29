import Foundation

/// Persisted stealth preferences for the cover shell.
/// Defaults are intentionally conservative so the host app stays hidden whenever backgrounded.
public struct CoverSettings: Codable, Equatable {
    /// Seconds the user may leave the app and return without re-entering the passcode.
    /// `0` means re-lock immediately on backgrounding.
    public var gracePeriodSeconds: TimeInterval

    /// Show a subtle draggable dot while unlocked to quickly lock back to the scanner.
    public var showQuickLockDot: Bool

    /// Re-lock to the scanner when the device is shaken while unlocked.
    public var shakeToLock: Bool

    /// Re-lock immediately if a screenshot is captured while unlocked.
    public var lockOnScreenshot: Bool

    public init(
        gracePeriodSeconds: TimeInterval = 0,
        showQuickLockDot: Bool = true,
        shakeToLock: Bool = true,
        lockOnScreenshot: Bool = false
    ) {
        self.gracePeriodSeconds = max(0, gracePeriodSeconds)
        self.showQuickLockDot = showQuickLockDot
        self.shakeToLock = shakeToLock
        self.lockOnScreenshot = lockOnScreenshot
    }

    public static let graceOptions: [(label: String, seconds: TimeInterval)] = [
        ("Immediately", 0),
        ("15 seconds", 15),
        ("1 minute", 60),
        ("5 minutes", 300)
    ]
}

/// Manages lock/unlock transitions, background grace timing, and failed-attempt backoff.
public final class CoverLockState {
    public private(set) var isUnlocked: Bool = false
    public private(set) var isShieldVisible: Bool = true
    public private(set) var failedAttempts: Int = 0
    public private(set) var lockoutUntil: Date?
    public private(set) var backgroundedAt: Date?

    public let maxAttemptsBeforeLockout: Int
    public let baseLockoutSeconds: TimeInterval

    public init(
        maxAttemptsBeforeLockout: Int = 5,
        baseLockoutSeconds: TimeInterval = 15
    ) {
        self.maxAttemptsBeforeLockout = max(1, maxAttemptsBeforeLockout)
        self.baseLockoutSeconds = max(1, baseLockoutSeconds)
    }

    public func isLockedOut(now: Date = Date()) -> Bool {
        guard let lockoutUntil else { return false }
        return now < lockoutUntil
    }

    public func remainingLockoutSeconds(now: Date = Date()) -> TimeInterval {
        guard let lockoutUntil else { return 0 }
        return max(0, lockoutUntil.timeIntervalSince(now))
    }

    public func unlock(now: Date = Date()) {
        guard !isLockedOut(now: now) else { return }
        isUnlocked = true
        isShieldVisible = false
        failedAttempts = 0
        lockoutUntil = nil
        backgroundedAt = nil
    }

    public func lock() {
        isUnlocked = false
        isShieldVisible = true
        backgroundedAt = nil
    }

    @discardableResult
    public func registerFailedAttempt(now: Date = Date()) -> TimeInterval {
        failedAttempts += 1
        if failedAttempts >= maxAttemptsBeforeLockout {
            let overflow = failedAttempts - maxAttemptsBeforeLockout
            let multiplier = pow(2.0, Double(min(overflow, 4)))
            let delay = baseLockoutSeconds * multiplier
            lockoutUntil = now.addingTimeInterval(delay)
            return delay
        }
        return 0
    }

    /// Always places the decoy shield up when the app resigns active or enters background
    /// so the iOS app switcher snapshot only ever shows the PDF scanner.
    public func handleWillResignActive(now: Date = Date()) {
        isShieldVisible = true
        if isUnlocked, backgroundedAt == nil {
            backgroundedAt = now
        }
    }

    /// Decides whether to reveal the unlocked host app again or stay locked after returning.
    /// Returns `true` if the host app should be shown immediately.
    @discardableResult
    public func handleDidBecomeActive(gracePeriodSeconds: TimeInterval, now: Date = Date()) -> Bool {
        guard isUnlocked else {
            isShieldVisible = true
            backgroundedAt = nil
            return false
        }

        if gracePeriodSeconds <= 0 {
            lock()
            return false
        }

        guard let backgroundedAt else {
            isShieldVisible = false
            return true
        }

        let elapsed = now.timeIntervalSince(backgroundedAt)
        self.backgroundedAt = nil

        if elapsed <= gracePeriodSeconds {
            isShieldVisible = false
            return true
        } else {
            lock()
            return false
        }
    }
}

/// Simple UserDefaults-backed persistence for CoverSettings.
public final class CoverSettingsStore {
    private let defaults: UserDefaults
    private let key = "com.clearfolio.cover.settings.v1"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func load() -> CoverSettings {
        guard let data = defaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode(CoverSettings.self, from: data) else {
            return CoverSettings()
        }
        return decoded
    }

    public func save(_ settings: CoverSettings) {
        if let data = try? JSONEncoder().encode(settings) {
            defaults.set(data, forKey: key)
        }
    }
}
