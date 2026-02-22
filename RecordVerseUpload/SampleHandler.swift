//
//  SampleHandler.swift
//  RecordVerseUpload
//
//  Broadcast Upload Extension — receives ALL screen content from iOS
//  and writes it to the shared App Group container.
//

import ReplayKit
import AVFoundation

class SampleHandler: RPBroadcastSampleHandler {

    // MARK: - Writer State (writerQueue only)
    private var writer: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var audioAppInput: AVAssetWriterInput?
    private var audioMicInput: AVAssetWriterInput?
    private var writerStarted = false

    private let writerQueue = DispatchQueue(label: "com.recordverse.upload.writer",
                                            qos: .userInitiated)

    // MARK: - Broadcast Lifecycle

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        AppGroup.ensureRecordingsDirectory()

        let url = makeOutputURL()
        do {
            let w = try AVAssetWriter(outputURL: url, fileType: .mov)
            // Audio inputs can be created eagerly — audio format is predictable.
            let audioSettings: [String: Any] = [
                AVFormatIDKey         : kAudioFormatMPEG4AAC,
                AVSampleRateKey       : 44100,
                AVNumberOfChannelsKey : 2,
                AVEncoderBitRateKey   : 128_000
            ]

            let appAudio = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
            appAudio.expectsMediaDataInRealTime = true
            if w.canAdd(appAudio) { w.add(appAudio) }

            let micAudio = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
            micAudio.expectsMediaDataInRealTime = true
            if w.canAdd(micAudio) { w.add(micAudio) }

            writer        = w
            videoInput    = nil  // created lazily from first video buffer
            audioAppInput = appAudio
            audioMicInput = micAudio
            writerStarted = false
        } catch {
            finishBroadcastWithError(
                NSError(domain: "RecordVerseUpload", code: -1,
                        userInfo: [NSLocalizedDescriptionKey: "Writer init failed: \(error.localizedDescription)"])
            )
            return
        }

        // Cross-process sync: tell main app we started
        let defaults = AppGroup.sharedDefaults
        defaults.set(true, forKey: AppGroup.isRecordingKey)
        defaults.set(Date(), forKey: AppGroup.startDateKey)
        defaults.synchronize()
        AppGroup.postDarwinNotification(AppGroup.broadcastStartedName)
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer,
                                      with sampleBufferType: RPSampleBufferType) {
        writerQueue.async { [weak self] in
            self?.handle(sampleBuffer, type: sampleBufferType)
        }
    }

    override func broadcastPaused() { }
    override func broadcastResumed() { }

    override func broadcastFinished() {
        // ⚠️ CRITICAL: iOS KILLS the extension process immediately after this
        // method returns. We MUST block until finishWriting completes.
        let semaphore = DispatchSemaphore(value: 0)

        writerQueue.sync {
            guard let writer = self.writer else { semaphore.signal(); return }

            guard self.writerStarted, writer.status == .writing else {
                // No data captured — clean up the empty file
                try? FileManager.default.removeItem(at: writer.outputURL)
                semaphore.signal()
                return
            }

            self.videoInput?.markAsFinished()
            self.audioAppInput?.markAsFinished()
            self.audioMicInput?.markAsFinished()

            writer.finishWriting {
                semaphore.signal()
            }
        }

        // Block this thread until finishWriting callback fires
        semaphore.wait()

        // Reset state
        writer        = nil
        videoInput    = nil
        audioAppInput = nil
        audioMicInput = nil
        writerStarted = false

        // Cross-process sync: tell main app we finished
        let defaults = AppGroup.sharedDefaults
        defaults.set(false, forKey: AppGroup.isRecordingKey)
        defaults.removeObject(forKey: AppGroup.startDateKey)
        defaults.synchronize()
        AppGroup.postDarwinNotification(AppGroup.broadcastFinishedName)
    }

    // MARK: - Buffer Handling (writerQueue)

    private func handle(_ buf: CMSampleBuffer, type: RPSampleBufferType) {
        guard let writer, writer.status != .failed,
              CMSampleBufferDataIsReady(buf) else { return }

        // Lazy video input — dimensions from the REAL first video buffer
        if type == .video, videoInput == nil,
           let fmt = CMSampleBufferGetFormatDescription(buf) {
            let dim = CMVideoFormatDescriptionGetDimensions(fmt)
            let vIn = AVAssetWriterInput(mediaType: .video, outputSettings: [
                AVVideoCodecKey  : AVVideoCodecType.h264,
                AVVideoWidthKey  : Int(dim.width),
                AVVideoHeightKey : Int(dim.height),
                AVVideoCompressionPropertiesKey: [
                    AVVideoAverageBitRateKey         : 6_000_000,   // 6 Mbps
                    AVVideoExpectedSourceFrameRateKey : 30,
                    AVVideoProfileLevelKey            : AVVideoProfileLevelH264HighAutoLevel
                ]
            ])
            vIn.expectsMediaDataInRealTime = true
            if writer.canAdd(vIn) { writer.add(vIn); videoInput = vIn }
        }

        // Start session on first video buffer so timestamps are anchored correctly
        if !writerStarted, videoInput != nil {
            writer.startWriting()
            writer.startSession(atSourceTime: CMSampleBufferGetPresentationTimeStamp(buf))
            writerStarted = true
        }

        guard writer.status == .writing else { return }

        // ⚠️ DROP frames if writer is busy — NEVER queue.
        // Broadcast extensions have a strict ~50 MB memory limit (Jetsam).
        switch type {
        case .video:
            if videoInput?.isReadyForMoreMediaData == true { videoInput?.append(buf) }
        case .audioApp:
            if audioAppInput?.isReadyForMoreMediaData == true { audioAppInput?.append(buf) }
        case .audioMic:
            if audioMicInput?.isReadyForMoreMediaData == true { audioMicInput?.append(buf) }
        @unknown default:
            break
        }
    }

    // MARK: - Helpers

    private func makeOutputURL() -> URL {
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        return AppGroup.recordingsURL
            .appendingPathComponent("RecordVerse_\(fmt.string(from: Date())).mov")
    }
}
