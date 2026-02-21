//
//  RecordingsListView.swift
//  RecordVerse
//
//  Created by Dilip Upadhyay on 21/02/26.
//

import SwiftUI

struct RecordingsListView: View {

    @ObservedObject var recorder: ScreenRecorder
    @State private var shareItem: RecordingSession?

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
                Button {
                    recorder.loadRecordings()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .foregroundStyle(Color(hex: "A78BFA"))
                }
            }
        }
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

    private func recordingRow(_ session: RecordingSession) -> some View {
        HStack(spacing: 14) {
            // Thumbnail placeholder
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(
                        LinearGradient(
                            colors: [Color(hex: "7C3AED").opacity(0.4), Color(hex: "A78BFA").opacity(0.2)],
                            startPoint: .topLeading, endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 60, height: 60)
                Image(systemName: "play.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(.white.opacity(0.8))
            }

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

            // Share button
            Button {
                shareItem = session
            } label: {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Color(hex: "A78BFA"))
                    .padding(10)
                    .background(Color(hex: "A78BFA").opacity(0.15), in: Circle())
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 4)
    }
}

// MARK: - Share Sheet

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

#Preview {
    NavigationStack {
        RecordingsListView(recorder: ScreenRecorder())
    }
}
