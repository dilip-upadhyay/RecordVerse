//
//  ScreenRecorder.swift
//  RecordVerse
//
//  Created by Dilip Upadhyay on 21/02/26.
//

import Foundation
import ReplayKit
import AVFoundation
import Combine
import UIKit
import CoreVideo

// NOT @MainActor — timer runs on main, Darwin notifications deliver on main.
// All @Published mutations happen on DispatchQueue.main.

final class ScreenRecorder: ObservableObject {

    // MARK: - Published State
    @Published var isRecording: Bool = false
    @Published var isSaving: Bool = false
    @Published var elapsedTime: TimeInterval = 0
    @Published var recordings: [RecordingSession] = []
    @Published var errorMessage: String?
    @Published var micEnabled: Bool = true

    // MARK: - Timer
    private var timer: AnyCancellable?
    private var broadcastStartDate: Date?

    // MARK: - Init

    init() {
        // Observe Darwin notifications from the Broadcast Extension
        AppGroup.observeDarwinNotification(AppGroup.broadcastStartedName) { [weak self] in
            DispatchQueue.main.async { self?.handleBroadcastStarted() }
        }
        AppGroup.observeDarwinNotification(AppGroup.broadcastFinishedName) { [weak self] in
            DispatchQueue.main.async { self?.handleBroadcastFinished() }
        }

        // Restore state if app was killed mid-broadcast and re-launched
        restoreRecordingStateIfNeeded()

        loadRecordings()
    }

    // MARK: - Cross-Process Handlers

    private func handleBroadcastStarted() {
        isRecording = true
        broadcastStartDate = AppGroup.sharedDefaults.object(forKey: AppGroup.startDateKey) as? Date ?? Date()
        startTimerFromBroadcastDate()
    }

    private func handleBroadcastFinished() {
        isRecording = false
        stopTimer()
        elapsedTime = 0
        broadcastStartDate = nil
        // Small delay to let the extension finish writing the file
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.loadRecordings()
        }
    }

    /// On app launch / foreground, check if a broadcast is still running.
    private func restoreRecordingStateIfNeeded() {
        let defaults = AppGroup.sharedDefaults
        let isActive = defaults.bool(forKey: AppGroup.isRecordingKey)
        if isActive, let startDate = defaults.object(forKey: AppGroup.startDateKey) as? Date {
            DispatchQueue.main.async {
                self.isRecording = true
                self.broadcastStartDate = startDate
                self.elapsedTime = max(0, Date().timeIntervalSince(startDate))
                self.startTimerFromBroadcastDate()
            }
        }
    }

    // MARK: - Timer (main thread)

    /// Timer that computes elapsed from broadcastStartDate so it's accurate
    /// even if the app was backgrounded for a long time.
    private func startTimerFromBroadcastDate() {
        stopTimer()
        if let start = broadcastStartDate {
            elapsedTime = max(0, Date().timeIntervalSince(start))
        }
        timer = Timer.publish(every: 1, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                guard let self, let start = self.broadcastStartDate else { return }
                self.elapsedTime = max(0, Date().timeIntervalSince(start))
            }
    }

    private func stopTimer() {
        timer?.cancel()
        timer = nil
    }

    // MARK: - Recordings Management

    func loadRecordings() {
        DispatchQueue.main.async {
            self.recordings = RecordingSession.loadAll(from: AppGroup.recordingsURL)
        }
    }

    func deleteRecording(_ session: RecordingSession) {
        try? FileManager.default.removeItem(at: session.url)
        DispatchQueue.main.async {
            self.recordings.removeAll { $0.id == session.id }
        }
    }

    // MARK: - Simulator Mock Recording

    #if targetEnvironment(simulator)

    static let isSimulator = true

    func startRecording() { startMockRecording() }
    func stopRecording()  { stopMockRecording()  }

    private func startMockRecording() {
        DispatchQueue.main.async {
            self.isRecording = true
            self.broadcastStartDate = Date()
            self.startTimerFromBroadcastDate()
        }
    }

    private func stopMockRecording() {
        let dur = elapsedTime
        DispatchQueue.main.async {
            self.isRecording = false
            self.stopTimer()
            self.isSaving = true
        }
        DispatchQueue.global(qos: .userInitiated).async {
            self.generateMockRecording(duration: dur)
        }
    }

    private func generateMockRecording(duration: TimeInterval) {
        AppGroup.ensureRecordingsDirectory()
        let url = makeMockOutputURL()
        try? FileManager.default.removeItem(at: url)

        let width = 390, height = 844, fps: Int32 = 30
        let totalFrames = max(1, Int(duration) * Int(fps))

        guard let writer = try? AVAssetWriter(outputURL: url, fileType: .mov) else {
            DispatchQueue.main.async { self.isSaving = false }
            return
        }

        let videoSettings: [String: Any] = [
            AVVideoCodecKey  : AVVideoCodecType.h264,
            AVVideoWidthKey  : width,
            AVVideoHeightKey : height
        ]
        let vIn = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        vIn.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: vIn,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height
            ]
        )
        if writer.canAdd(vIn) { writer.add(vIn) }

        writer.startWriting()
        writer.startSession(atSourceTime: .zero)

        let timeScale: Int32 = 600
        for i in 0..<totalFrames {
            while !vIn.isReadyForMoreMediaData { Thread.sleep(forTimeInterval: 0.01) }
            if let pb = makeFrame(index: i, total: totalFrames, width: width, height: height) {
                let pts = CMTime(value: CMTimeValue(i * Int(timeScale / fps)), timescale: timeScale)
                adaptor.append(pb, withPresentationTime: pts)
            }
        }

        vIn.markAsFinished()
        let sem = DispatchSemaphore(value: 0)
        writer.finishWriting { sem.signal() }
        sem.wait()

        if writer.status == .completed {
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize)
                .flatMap { Int64($0) } ?? 0
            let session = RecordingSession(id: UUID(), url: url, date: Date(),
                                          duration: duration, fileSize: size)
            DispatchQueue.main.async {
                self.recordings.insert(session, at: 0)
                self.isSaving = false
                self.elapsedTime = 0
            }
        } else {
            DispatchQueue.main.async {
                self.errorMessage = writer.error?.localizedDescription ?? "Mock write failed"
                self.isSaving = false
                self.elapsedTime = 0
            }
        }
    }

    private func makeFrame(index: Int, total: Int, width: Int, height: Int) -> CVPixelBuffer? {
        var pb: CVPixelBuffer?
        guard CVPixelBufferCreate(kCFAllocatorDefault, width, height,
                                  kCVPixelFormatType_32BGRA, [
                                      kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                                      kCVPixelBufferWidthKey as String: width,
                                      kCVPixelBufferHeightKey as String: height
                                  ] as CFDictionary, &pb) == kCVReturnSuccess,
              let pb else { return nil }

        CVPixelBufferLockBaseAddress(pb, [])
        defer { CVPixelBufferUnlockBaseAddress(pb, []) }

        guard let ctx = CGContext(
            data: CVPixelBufferGetBaseAddress(pb),
            width: width, height: height,
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(pb),
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        ) else { return nil }

        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: 1, y: -1)

        let progress  = CGFloat(index) / CGFloat(max(total - 1, 1))
        let hue       = progress.truncatingRemainder(dividingBy: 1.0)
        let topColor  = UIColor(hue: hue, saturation: 0.8, brightness: 0.6, alpha: 1).cgColor
        let botColor  = UIColor(hue: (hue + 0.3).truncatingRemainder(dividingBy: 1.0),
                                saturation: 0.9, brightness: 0.3, alpha: 1).cgColor
        guard let gradient = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: [topColor, botColor] as CFArray,
            locations: [0, 1]
        ) else { return pb }

        ctx.drawLinearGradient(gradient, start: .zero,
                               end: CGPoint(x: 0, y: CGFloat(height)), options: [])

        UIGraphicsPushContext(ctx)
        let label = "RecordVerse · Simulator Test · Frame \(index + 1)/\(total)" as NSString
        label.draw(
            in: CGRect(x: 20, y: CGFloat(height) / 2 - 20, width: CGFloat(width) - 40, height: 40),
            withAttributes: [.foregroundColor: UIColor.white, .font: UIFont.boldSystemFont(ofSize: 18)]
        )
        UIGraphicsPopContext()
        return pb
    }

    private func makeMockOutputURL() -> URL {
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        return AppGroup.recordingsURL
            .appendingPathComponent("RecordVerse_\(fmt.string(from: Date())).mov")
    }

    #else

    // Real device — no mock; recording handled entirely by the Broadcast Extension.
    static let isSimulator = false

    #endif
}
