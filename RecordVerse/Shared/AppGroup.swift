//
//  AppGroup.swift
//  RecordVerse
//
//  Shared between the main app and the Broadcast Upload Extension.
//  Both targets must include this file in their Compile Sources.
//

import Foundation

enum AppGroup {
    /// The App Group identifier. Must match the entitlement added in
    /// Xcode → Signing & Capabilities for BOTH targets.
    static let id = "group.com.recordverse.shared"

    /// UserDefaults key → true while a broadcast session is active.
    static let isRecordingKey = "isRecording"

    /// UserDefaults key → Date when broadcast started (for timer recovery).
    static let startDateKey = "broadcastStartDate"

    // MARK: - Directories

    /// Root of the shared container.
    static var containerURL: URL {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id)!
    }

    /// All recordings are stored here (main app + extension both read/write).
    static var recordingsURL: URL {
        containerURL.appendingPathComponent("Recordings", isDirectory: true)
    }

    /// Creates the Recordings directory if it doesn't already exist.
    static func ensureRecordingsDirectory() {
        try? FileManager.default.createDirectory(
            at: recordingsURL,
            withIntermediateDirectories: true
        )
    }

    // MARK: - Shared Defaults

    static var sharedDefaults: UserDefaults {
        UserDefaults(suiteName: id)!
    }

    // MARK: - Darwin Notifications (Cross-Process)

    static let broadcastStartedName  = "com.recordverse.broadcastStarted"  as CFString
    static let broadcastFinishedName = "com.recordverse.broadcastFinished" as CFString

    /// Post a Darwin notification visible to all processes in this App Group.
    static func postDarwinNotification(_ name: CFString) {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterPostNotification(center, CFNotificationName(name), nil, nil, true)
    }

    /// Observe a Darwin notification on the current run loop.
    static func observeDarwinNotification(_ name: CFString, callback: @escaping () -> Void) {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        let observer = UnsafeRawPointer(Unmanaged.passUnretained(center).toOpaque())

        // Store the callback in a static dictionary keyed by name
        _darwinCallbacks[name as String] = callback

        CFNotificationCenterAddObserver(
            center,
            observer,
            { _, _, cfName, _, _ in
                guard let cfName else { return }
                let key = cfName.rawValue as String
                AppGroup._darwinCallbacks[key]?()
            },
            name,
            nil,
            .deliverImmediately
        )
    }

    /// Internal storage for Darwin notification callbacks.
    private static var _darwinCallbacks: [String: () -> Void] = [:]
}
