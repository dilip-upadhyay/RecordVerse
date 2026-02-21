//
//  ContentView.swift
//  RecordVerse
//
//  Created by Dilip Upadhyay on 21/02/26.
//

import SwiftUI

struct ContentView: View {

    @StateObject private var recorder = ScreenRecorder()

    var body: some View {
        TabView {
            // MARK: Record Tab
            RecordingControlsView(recorder: recorder)
                .tabItem {
                    Label("Record", systemImage: "record.circle")
                }

            // MARK: Recordings Tab
            NavigationStack {
                RecordingsListView(recorder: recorder)
            }
            .tabItem {
                Label("Recordings", systemImage: "film.stack")
            }
            .badge(recorder.recordings.count > 0 ? recorder.recordings.count : 0)
        }
        .tint(Color(hex: "A78BFA"))
        // Dark tab bar to match the overall theme
        .onAppear {
            let appearance = UITabBarAppearance()
            appearance.configureWithOpaqueBackground()
            appearance.backgroundColor = UIColor(red: 0.04, green: 0.04, blue: 0.10, alpha: 1)
            UITabBar.appearance().standardAppearance = appearance
            UITabBar.appearance().scrollEdgeAppearance = appearance
        }
    }
}

#Preview {
    ContentView()
}
