//
//  RecordingSession.swift
//  RecordVerse
//
//  Created by Dilip Upadhyay on 21/02/26.
//

import Foundation
import AVFoundation

struct RecordingSession: Identifiable, Equatable {
    let id: UUID
    let url: URL
    let date: Date
    var duration: TimeInterval
    var fileSize: Int64

    // MARK: - Computed

    var fileName: String { url.lastPathComponent }

    var formattedDuration: String {
        let minutes = Int(duration) / 60
        let seconds = Int(duration) % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }

    var formattedFileSize: String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useMB, .useKB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: fileSize)
    }

    var formattedDate: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    // MARK: - Static Loader

    /// Loads all recordings from the given directory.
    /// Also cleans up orphaned / corrupted files (from extension OOM crashes).
    static func loadAll(from directory: URL) -> [RecordingSession] {
        // Ensure directory exists
        try? FileManager.default.createDirectory(at: directory,
                                                  withIntermediateDirectories: true)

        guard let files = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.creationDateKey, .fileSizeKey],
            options: .skipsHiddenFiles
        ) else { return [] }

        let cutoff = Date().addingTimeInterval(-2 * 3600)  // 2 hours ago

        return files
            .filter { ["mp4", "mov"].contains($0.pathExtension.lowercased()) }
            .compactMap { url -> RecordingSession? in
                let asset = AVURLAsset(url: url)

                // Orphan cleanup: delete unreadable files older than 2 hours
                // (from extension crashes / Jetsam kills)
                if !asset.isReadable {
                    let created = (try? url.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? Date()
                    if created < cutoff {
                        try? FileManager.default.removeItem(at: url)
                    }
                    return nil
                }

                let values = try? url.resourceValues(forKeys: [.creationDateKey, .fileSizeKey])
                let date = values?.creationDate ?? Date()
                let size = Int64(values?.fileSize ?? 0)
                let duration = asset.duration.seconds.isNaN ? 0 : asset.duration.seconds

                return RecordingSession(
                    id: UUID(),
                    url: url,
                    date: date,
                    duration: duration,
                    fileSize: size
                )
            }
            .sorted { $0.date > $1.date }
    }
}
