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

// NOT @MainActor — all AVFoundation work runs on `writerQueue`.
// All @Published mutations explicitly dispatched to DispatchQueue.main.

final class ScreenRecorder: ObservableObject {

    // MARK: - Published State
    @Published var isRecording: Bool = false
    @Published var isSaving: Bool = false
    @Published var elapsedTime: TimeInterval = 0
    @Published var recordings: [RecordingSession] = []
    @Published var errorMessage: String?
    @Published var micEnabled: Bool = true

    // MARK: - Simulator detection
    static let isSimulator: Bool = {
        #if targetEnvironment(simulator)
        return true
        #else
        return false
        #endif
    }()

    // MARK: - Private AVFoundation (only on writerQueue)
    private var assetWriter: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var audioInput: AVAssetWriterInput?
    private var writerStarted = false
    private let writerQueue = DispatchQueue(label: "com.recordverse.writer", qos: .userInitiated)

    // MARK: - Timer
    private var timer: AnyCancellable?
    private var _duration: TimeInterval = 0

    // MARK: - Init
    init() { loadRecordings() }

    // MARK: - Public API

    func startRecording() {
        // ── Simulator path ──────────────────────────────────────────────────
        // ReplayKit delivers zero sample buffers in the iOS Simulator.
        // Generate a synthetic test recording so the gallery pipeline can be
        // exercised without a real device.
        #if targetEnvironment(simulator)
        startMockRecording()
        return
        #endif

        // ── Real device path ─────────────────────────────────────────────────
        let rp = RPScreenRecorder.shared()
        guard !rp.isRecording, rp.isAvailable else {
            if !rp.isAvailable { publishError("Screen recording is not available on this device.") }
            return
        }

        let url = makeOutputURL()
        var setupError: String?
        writerQueue.sync { setupError = self.buildWriter(at: url) }
        if let msg = setupError { publishError(msg); return }

        rp.isMicrophoneEnabled = micEnabled

        rp.startCapture(
            handler: { [weak self] buf, type, err in
                guard let self else { return }
                if let err { self.publishError(err.localizedDescription); return }
                self.writerQueue.async { self.handleBuffer(buf, type: type) }
            },
            completionHandler: { [weak self] err in
                guard let self else { return }
                if let err { self.publishError(err.localizedDescription); return }
                DispatchQueue.main.async {
                    self.isRecording = true
                    self.startTimer()
                }
            }
        )
    }

    func stopRecording() {
        #if targetEnvironment(simulator)
        stopMockRecording()
        return
        #endif

        let rp = RPScreenRecorder.shared()
        guard rp.isRecording else { return }
        let dur = _duration

        rp.stopCapture { [weak self] err in
            guard let self else { return }
            DispatchQueue.main.async {
                self.isRecording = false
                self.stopTimer()
                self.isSaving = true
            }
            if let err { self.publishError(err.localizedDescription); return }
            self.writerQueue.async { self.finalizeWriter(duration: dur) }
        }
    }

    func deleteRecording(_ session: RecordingSession) {
        try? FileManager.default.removeItem(at: session.url)
        DispatchQueue.main.async { self.recordings.removeAll { $0.id == session.id } }
    }

    func loadRecordings() {
        DispatchQueue.main.async {
            self.recordings = RecordingSession.loadAll(from: self.documentsDir)
        }
    }

    // MARK: - Mock Recording (Simulator only)

    private var mockTimer: AnyCancellable?

    private func startMockRecording() {
        DispatchQueue.main.async {
            self.isRecording = true
            self.startTimer()
        }
    }

    private func stopMockRecording() {
        let dur = _duration
        DispatchQueue.main.async {
            self.isRecording = false
            self.stopTimer()
            self.isSaving = true
        }
        writerQueue.async { self.generateMockRecording(duration: dur) }
    }

    /// Generates a synthetic .mov file with animated colour frames so the
    /// Recordings gallery and playback can be fully tested on the Simulator.
    private func generateMockRecording(duration: TimeInterval) {
        let url = makeOutputURL()
        try? FileManager.default.removeItem(at: url)

        let width  = 390
        let height = 844
        let fps: Int32 = 30
        let totalFrames = max(1, Int(duration) * Int(fps))

        guard let writer = try? AVAssetWriter(outputURL: url, fileType: .mov) else {
            DispatchQueue.main.async { self.isSaving = false }
            return
        }

        let videoSettings: [String: Any] = [
            AVVideoCodecKey : AVVideoCodecType.h264,
            AVVideoWidthKey : width,
            AVVideoHeightKey: height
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
            if let pixelBuffer = makeFrame(index: i, total: totalFrames, width: width, height: height) {
                let pts = CMTime(value: CMTimeValue(i * Int(timeScale / fps)), timescale: timeScale)
                adaptor.append(pixelBuffer, withPresentationTime: pts)
            }
        }

        vIn.markAsFinished()
        writer.finishWriting { [weak self] in
            guard let self else { return }
            if writer.status == .completed {
                let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize)
                    .flatMap { Int64($0) } ?? 0
                let session = RecordingSession(
                    id: UUID(), url: url, date: Date(),
                    duration: duration, fileSize: size
                )
                DispatchQueue.main.async {
                    self.recordings.insert(session, at: 0)
                    self.isSaving  = false
                    self.elapsedTime = 0
                }
            } else {
                DispatchQueue.main.async {
                    self.errorMessage = writer.error?.localizedDescription ?? "Mock write failed"
                    self.isSaving  = false
                    self.elapsedTime = 0
                }
            }
        }
    }

    /// Renders a gradient frame that shifts hue over time to produce visible motion.
    private func makeFrame(index: Int, total: Int, width: Int, height: Int) -> CVPixelBuffer? {
        var pb: CVPixelBuffer?
        let attrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height
        ]
        guard CVPixelBufferCreate(kCFAllocatorDefault, width, height,
                                  kCVPixelFormatType_32BGRA, attrs as CFDictionary, &pb) == kCVReturnSuccess,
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

        // ── Fix coordinate system ────────────────────────────────────────────
        // CGContext from CVPixelBuffer has Y=0 at BOTTOM (CG convention).
        // UIKit drawing (NSString.draw) expects Y=0 at TOP.
        // Applying a vertical flip makes both the gradient and text render correctly.
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: 1, y: -1)

        // ── Animated hue gradient ────────────────────────────────────────────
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

        // With the flipped CTM, y=0 is now the visual top → gradient goes top→bottom
        ctx.drawLinearGradient(gradient,
                               start: .zero,
                               end: CGPoint(x: 0, y: CGFloat(height)),
                               options: [])

        // ── Text overlay ─────────────────────────────────────────────────────
        // UIGraphicsPushContext makes UIKit draw into our flipped CGContext.
        UIGraphicsPushContext(ctx)
        let label = "RecordVerse  ·  Simulator Test  ·  Frame \(index + 1)/\(total)" as NSString
        label.draw(
            in: CGRect(x: 20, y: CGFloat(height) / 2 - 20, width: CGFloat(width) - 40, height: 40),
            withAttributes: [
                .foregroundColor: UIColor.white,
                .font: UIFont.boldSystemFont(ofSize: 18)
            ]
        )
        UIGraphicsPopContext()

        return pb
    }

    // MARK: - Real Device: Writer Setup

    private func buildWriter(at url: URL) -> String? {
        try? FileManager.default.removeItem(at: url)
        do {
            let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
            let nb = UIScreen.main.nativeBounds
            let videoSettings: [String: Any] = [
                AVVideoCodecKey : AVVideoCodecType.h264,
                AVVideoWidthKey : Int(nb.width),
                AVVideoHeightKey: Int(nb.height),
                AVVideoCompressionPropertiesKey: [
                    AVVideoAverageBitRateKey        : 6_000_000,
                    AVVideoProfileLevelKey          : AVVideoProfileLevelH264HighAutoLevel,
                    AVVideoExpectedSourceFrameRateKey: 60
                ]
            ]
            let vIn = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
            vIn.expectsMediaDataInRealTime = true
            // Portrait orientation transform — RPScreenRecorder delivers frames
            // rotated 90° CCW relative to portrait, so we embed the correct
            // rotation in the track metadata so players display it upright.
            vIn.transform = CGAffineTransform(rotationAngle: .pi / 2)
            if writer.canAdd(vIn) { writer.add(vIn); videoInput = vIn }

            let audioSettings: [String: Any] = [
                AVFormatIDKey        : kAudioFormatMPEG4AAC,
                AVSampleRateKey      : 44100,
                AVNumberOfChannelsKey: 2,
                AVEncoderBitRateKey  : 128_000
            ]
            let aIn = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
            aIn.expectsMediaDataInRealTime = true
            if writer.canAdd(aIn) { writer.add(aIn); audioInput = aIn }

            assetWriter   = writer
            writerStarted = false
            return nil
        } catch {
            return "Writer setup failed: \(error.localizedDescription)"
        }
    }

    // MARK: - Real Device: Buffer Handling (writerQueue)

    private func handleBuffer(_ buf: CMSampleBuffer, type: RPSampleBufferType) {
        guard let writer = assetWriter,
              writer.status != .failed,
              CMSampleBufferDataIsReady(buf) else { return }

        if !writerStarted {
            let pts = CMSampleBufferGetPresentationTimeStamp(buf)
            if writer.startWriting() {
                writer.startSession(atSourceTime: pts)
                writerStarted = true
            } else {
                publishError("Writer failed to start: \(writer.error?.localizedDescription ?? "unknown")")
                return
            }
        }

        guard writer.status == .writing else { return }

        switch type {
        case .video:
            if videoInput?.isReadyForMoreMediaData == true { videoInput?.append(buf) }
        case .audioApp, .audioMic:
            if audioInput?.isReadyForMoreMediaData == true { audioInput?.append(buf) }
        @unknown default: break
        }
    }

    // MARK: - Real Device: Finalize (writerQueue)

    private func finalizeWriter(duration: TimeInterval) {
        guard let writer = assetWriter else {
            DispatchQueue.main.async { self.isSaving = false }
            return
        }

        guard writerStarted, writer.status == .writing else {
            let detail = writer.error?.localizedDescription ?? "No data was captured."
            cleanup()
            DispatchQueue.main.async {
                self.isSaving = false; self.elapsedTime = 0
                self.errorMessage = detail
            }
            return
        }

        videoInput?.markAsFinished()
        audioInput?.markAsFinished()
        let url = writer.outputURL
        let saveDate = Date()

        writer.finishWriting { [weak self] in
            guard let self else { return }
            self.cleanup()
            if writer.status == .completed {
                let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize)
                    .flatMap { Int64($0) } ?? 0
                let session = RecordingSession(id: UUID(), url: url, date: saveDate,
                                              duration: duration, fileSize: size)
                DispatchQueue.main.async {
                    self.recordings.insert(session, at: 0)
                    self.isSaving = false; self.elapsedTime = 0
                }
            } else {
                let msg = writer.error?.localizedDescription ?? "Unknown write error"
                DispatchQueue.main.async {
                    self.errorMessage = "Save failed: \(msg)"
                    self.isSaving = false; self.elapsedTime = 0
                }
            }
        }
    }

    private func cleanup() {
        assetWriter = nil; videoInput = nil; audioInput = nil; writerStarted = false
    }

    // MARK: - Timer (main thread)

    private func startTimer() {
        _duration = 0
        timer = Timer.publish(every: 1, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                self?.elapsedTime += 1
                self?._duration   += 1
            }
    }

    private func stopTimer() { timer?.cancel(); timer = nil }

    // MARK: - Helpers

    private func makeOutputURL() -> URL {
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        return documentsDir.appendingPathComponent("RecordVerse_\(fmt.string(from: Date())).mov")
    }

    private var documentsDir: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    private func publishError(_ msg: String) {
        DispatchQueue.main.async { self.errorMessage = msg }
    }
}
