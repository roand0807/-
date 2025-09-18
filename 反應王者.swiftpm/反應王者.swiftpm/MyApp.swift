import SwiftUI

@main
struct MyApp: App {
    @StateObject private var leaderboard = Leaderboard()
    
    var body: some Scene {
        WindowGroup {
            GameView()
                .environmentObject(leaderboard)
                .onAppear { SoundManager.shared.playBGM(named: "bgm.mp3") }
                .onDisappear { SoundManager.shared.stopBGM() }
        }
    }
}
