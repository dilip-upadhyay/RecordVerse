//
//  RecordingSession.swift
//  RecordVerse
//
//  Created by Dilip Upadhyay on 21/02/26.
//

import Foundation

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

    static func loadAll(from directory: URL) -> [RecordingSession] {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.creationDateKey, .fileSizeKey],
            options: .skipsHiddenFiles
        ) else { return [] }

        return files
            .filter { ["mp4", "mov"].contains($0.pathExtension.lowercased()) }
            .compactMap { url -> RecordingSession? in
                let values = try? url.resourceValues(forKeys: [.creationDateKey, .fileSizeKey])
                let date = values?.creationDate ?? Date()
                let size = Int64(values?.fileSize ?? 0)
                // Duration is unknown for pre-existing files; we'll use AVAsset to derive it
                let asset = AVURLAsset(url: url)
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

// Allow AVURLAsset import
import AVFoundation
