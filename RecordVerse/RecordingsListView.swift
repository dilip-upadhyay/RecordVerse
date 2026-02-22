//
//  RecordingsListView.swift
//  RecordVerse
//
//  Created by Dilip Upadhyay on 21/02/26.
//

import SwiftUI
import AVKit

struct RecordingsListView: View {

    @ObservedObject var recorder: ScreenRecorder
    @State private var playSession: RecordingSession?   // triggers player sheet
    @State private var shareItem:  RecordingSession?   // triggers share sheet

    var body: some View {
        ZStack {
            Color(hex: "0A0A1A").ignoresSafeArea()

            if recorder.recordings.isEmpty {
                emptyState
            } else {
                recordingsList
            }
        }
        .navigationTitle("Recordings")
        .navigationBarTitleDisplayMode(.large)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button { recorder.loadRecordings() } label: {
                    Image(systemName: "arrow.clockwise")
                        .foregroundStyle(Color(hex: "A78BFA"))
                }
            }
        }
        // ── Video Player (fullScreenCover avoids conflict with the share .sheet) ─
        .fullScreenCover(item: $playSession) { session in
            VideoPlayerSheet(url: session.url)
        }
        // ── Share sheet ────────────────────────────────────────────────────────
        .sheet(item: $shareItem) { session in
            ShareSheet(url: session.url)
        }
    }

    // MARK: - Empty State

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "film.stack")
                .font(.system(size: 64))
                .foregroundStyle(Color(hex: "A78BFA").opacity(0.5))
            Text("No Recordings Yet")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.white.opacity(0.7))
            Text("Start a recording from the\nRecord tab to see it here.")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.4))
                .multilineTextAlignment(.center)
        }
    }

    // MARK: - List

    private var recordingsList: some View {
        List {
            ForEach(recorder.recordings) { session in
                recordingRow(session)
                    // simultaneousGesture fires even when inner Buttons absorb taps
                    .simultaneousGesture(TapGesture().onEnded { playSession = session })
                    .listRowBackground(Color(hex: "12122A"))
                    .listRowSeparatorTint(.white.opacity(0.08))
            }
            .onDelete { indexSet in
                for index in indexSet {
                    recorder.deleteRecording(recorder.recordings[index])
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    // MARK: - Row

    private func recordingRow(_ session: RecordingSession) -> some View {
        HStack(spacing: 14) {

            // Thumbnail
            ThumbnailView(url: session.url)
                .frame(width: 64, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 10))

            // Info
            VStack(alignment: .leading, spacing: 4) {
                Text(session.fileName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                HStack(spacing: 10) {
                    Label(session.formattedDuration, systemImage: "clock")
                    Label(session.formattedFileSize, systemImage: "internaldrive")
                }
                .font(.caption)
                .foregroundStyle(.white.opacity(0.5))

                Text(session.formattedDate)
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.35))
            }

            Spacer()

            // Action buttons
            HStack(spacing: 8) {
                // Play button
                Button { playSession = session } label: {
                    Image(systemName: "play.fill")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(Color(hex: "7C3AED"), in: Circle())
                }
                .buttonStyle(.plain)

                // Share button
                Button { shareItem = session } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Color(hex: "A78BFA"))
                        .frame(width: 36, height: 36)
                        .background(Color(hex: "A78BFA").opacity(0.15), in: Circle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 4)
    }
}

// MARK: - Video Player Sheet

struct VideoPlayerSheet: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer?

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()

            if let player {
                VideoPlayer(player: player)
                    .ignoresSafeArea()
            }

            // Close button
            Button { dismiss() } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(.white.opacity(0.85))
                    .shadow(color: .black.opacity(0.5), radius: 4)
            }
            .padding(.top, 56)
            .padding(.trailing, 20)
        }
        .onAppear {
            let p = AVPlayer(url: url)
            player = p
            p.play()   // auto-play when sheet opens
        }
        .onDisappear {
            player?.pause()
            player = nil
        }
    }
}

// MARK: - Thumbnail View

/// Generates a thumbnail from the first frame of the video asynchronously.
struct ThumbnailView: View {
    let url: URL
    @State private var thumbnail: UIImage?

    var body: some View {
        ZStack {
            if let thumbnail {
                Image(uiImage: thumbnail)
                    .resizable()
                    .scaledToFill()
            } else {
                // Placeholder while thumbnail loads
                LinearGradient(
                    colors: [Color(hex: "7C3AED").opacity(0.4), Color(hex: "A78BFA").opacity(0.2)],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                )
                Image(systemName: "play.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(.white.opacity(0.7))
            }
        }
        .task { await loadThumbnail() }
    }

    private func loadThumbnail() async {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 128, height: 128)

        let time = CMTime(seconds: 0.1, preferredTimescale: 600)
        if let cgImage = try? await generator.image(at: time).image {
            thumbnail = UIImage(cgImage: cgImage)
        }
    }
}

// MARK: - Share Sheet

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ uvc: UIActivityViewController, context: Context) {}
}

#Preview {
    NavigationStack {
        RecordingsListView(recorder: ScreenRecorder())
    }
}
