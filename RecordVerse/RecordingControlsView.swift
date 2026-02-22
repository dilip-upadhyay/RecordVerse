//
//  RecordingControlsView.swift
//  RecordVerse
//
//  Created by Dilip Upadhyay on 21/02/26.
//

import SwiftUI
import ReplayKit

struct RecordingControlsView: View {

    @ObservedObject var recorder: ScreenRecorder
    @State private var pulse = false

    var body: some View {
        ZStack {
            // Background gradient
            LinearGradient(
                colors: [Color(hex: "0A0A1A"), Color(hex: "12122A")],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 40) {
                headerSection
                Spacer()
                timerDisplay
                statusBadge
                Spacer()
                recordButton
                micToggle
                Spacer()
            }
            .padding(.horizontal, 24)
        }
        // Refresh list when app enters foreground (broadcast may have stopped)
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            recorder.loadRecordings()
        }
        // Surface errors as alerts
        .alert("Recording Error", isPresented: Binding(
            get: { recorder.errorMessage != nil },
            set: { if !$0 { recorder.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { recorder.errorMessage = nil }
        } message: {
            Text(recorder.errorMessage ?? "")
        }
    }

    // MARK: - Sub-views

    private var headerSection: some View {
        VStack(spacing: 6) {
            Text("RecordVerse")
                .font(.system(size: 32, weight: .bold, design: .rounded))
                .foregroundStyle(
                    LinearGradient(
                        colors: [.white, Color(hex: "A78BFA")],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
            Text("Screen Recorder")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.5))

            // Simulator badge
            if ScreenRecorder.isSimulator {
                Label("Simulator Mode — test clip only", systemImage: "desktopcomputer")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(Color(hex: "FCD34D"))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(Color(hex: "FCD34D").opacity(0.12), in: Capsule())
                    .padding(.top, 4)
            }
        }
        .padding(.top, 16)
    }

    private var timerDisplay: some View {
        VStack(spacing: 8) {
            Text(formattedTime)
                .font(.system(size: 72, weight: .thin, design: .monospaced))
                .foregroundStyle(.white)
                .contentTransition(.numericText())
                .animation(.spring(duration: 0.3), value: recorder.elapsedTime)

            if recorder.isSaving {
                Label("Saving…", systemImage: "arrow.down.circle.fill")
                    .font(.caption)
                    .foregroundStyle(Color(hex: "A78BFA"))
                    .transition(.opacity)
            }
        }
    }

    private var statusBadge: some View {
        HStack(spacing: 8) {
            if recorder.isRecording {
                Circle()
                    .fill(Color.red)
                    .frame(width: 10, height: 10)
                    .scaleEffect(pulse ? 1.3 : 0.8)
                    .animation(.easeInOut(duration: 0.6).repeatForever(), value: pulse)
                    .onAppear { pulse = true }
                    .onDisappear { pulse = false }
                Text("RECORDING")
                    .font(.caption.weight(.semibold))
                    .tracking(2)
                    .foregroundStyle(.red)
            } else {
                Circle()
                    .fill(Color.white.opacity(0.3))
                    .frame(width: 10, height: 10)
                Text("IDLE")
                    .font(.caption.weight(.semibold))
                    .tracking(2)
                    .foregroundStyle(.white.opacity(0.4))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.white.opacity(0.07), in: Capsule())
    }

    // MARK: - Record Button

    private var recordButton: some View {
        ZStack {
            // Outer glow ring while recording
            if recorder.isRecording {
                Circle()
                    .strokeBorder(Color.red.opacity(0.4), lineWidth: 6)
                    .frame(width: 120, height: 120)
                    .scaleEffect(pulse ? 1.25 : 1.0)
                    .animation(.easeInOut(duration: 0.9).repeatForever(), value: pulse)
            }

            // Main button circle (decorative layer)
            Circle()
                .fill(
                    recorder.isRecording
                    ? AnyShapeStyle(Color.red)
                    : AnyShapeStyle(LinearGradient(
                        colors: [Color(hex: "7C3AED"), Color(hex: "A78BFA")],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ))
                )
                .frame(width: 96, height: 96)
                .shadow(
                    color: recorder.isRecording ? .red.opacity(0.6) : Color(hex: "7C3AED").opacity(0.6),
                    radius: 20, x: 0, y: 8
                )

            // Icon
            Image(systemName: recorder.isRecording ? "stop.fill" : "record.circle")
                .font(.system(size: 36, weight: .medium))
                .foregroundStyle(.white)
                .contentTransition(.symbolEffect(.replace))

            // --- The actual tap target ---
            #if targetEnvironment(simulator)
            // Simulator: use a regular Button (mock recording)
            Color.clear
                .frame(width: 96, height: 96)
                .contentShape(Circle())
                .onTapGesture {
                    withAnimation(.spring(duration: 0.4)) {
                        if recorder.isRecording {
                            recorder.stopRecording()
                        } else {
                            recorder.startRecording()
                        }
                    }
                }
            #else
            // Real device: overlay the system broadcast picker.
            // It's transparent and sized to match our decorative button.
            // `preferredExtension` scopes to our extension → 1 tap start.
            if recorder.isRecording {
                // While recording, a simple stop button
                Color.clear
                    .frame(width: 96, height: 96)
                    .contentShape(Circle())
                    .onTapGesture {
                        // Stopping the broadcast must be done via RPBroadcastActivityViewController
                        // or the red status bar. We can't programmatically stop a broadcast.
                        // Show a hint to the user.
                        recorder.errorMessage = "Tap the red bar at the top of your screen to stop the broadcast."
                    }
            } else {
                BroadcastPickerRepresentable()
                    .frame(width: 96, height: 96)
                    .clipShape(Circle())
            }
            #endif
        }
        .disabled(recorder.isSaving)
        .scaleEffect(recorder.isSaving ? 0.92 : 1.0)
        .animation(.spring(duration: 0.3), value: recorder.isSaving)
    }

    private var micToggle: some View {
        Toggle(isOn: $recorder.micEnabled) {
            Label("Microphone", systemImage: recorder.micEnabled ? "mic.fill" : "mic.slash.fill")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.white.opacity(0.8))
        }
        .toggleStyle(SwitchToggleStyle(tint: Color(hex: "7C3AED")))
        .disabled(recorder.isRecording)
        .padding(.horizontal, 32)
        .padding(.vertical, 14)
        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 16))
        .padding(.horizontal, 16)
    }

    // MARK: - Helpers

    private var formattedTime: String {
        let total = Int(recorder.elapsedTime)
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        return h > 0
            ? String(format: "%02d:%02d:%02d", h, m, s)
            : String(format: "%02d:%02d", m, s)
    }
}

// MARK: - RPSystemBroadcastPickerView Wrapper

#if !targetEnvironment(simulator)
/// Wraps RPSystemBroadcastPickerView (UIKit) for use in SwiftUI.
/// The view is made fully transparent so our decorative button shows through.
/// `preferredExtension` ensures only RecordVerse appears — no Zoom/Teams picker.
struct BroadcastPickerRepresentable: UIViewRepresentable {

    func makeUIView(context: Context) -> RPSystemBroadcastPickerView {
        let picker = RPSystemBroadcastPickerView(frame: CGRect(x: 0, y: 0, width: 96, height: 96))
        picker.preferredExtension = Bundle.main.bundleIdentifier.map { $0 + ".UploadExtension" }
        picker.showsMicrophoneButton = false
        // Make the system button transparent — our SwiftUI circle shows through.
        if let btn = picker.subviews.first(where: { $0 is UIButton }) as? UIButton {
            btn.setImage(nil, for: .normal)
            btn.setImage(nil, for: .highlighted)
            btn.tintColor = .clear
        }
        picker.backgroundColor = .clear
        return picker
    }

    func updateUIView(_ uiView: RPSystemBroadcastPickerView, context: Context) { }
}
#endif

// MARK: - Hex Color Helper
extension Color {
    init(hex: String) {
        var cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("#") { cleaned.removeFirst() }
        let scanner = Scanner(string: cleaned)
        var rgb: UInt64 = 0
        scanner.scanHexInt64(&rgb)
        let r = Double((rgb >> 16) & 0xFF) / 255
        let g = Double((rgb >> 8) & 0xFF) / 255
        let b = Double(rgb & 0xFF) / 255
        self.init(red: r, green: g, blue: b)
    }
}

#Preview {
    RecordingControlsView(recorder: ScreenRecorder())
}
