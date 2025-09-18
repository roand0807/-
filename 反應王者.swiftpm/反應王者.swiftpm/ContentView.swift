import SwiftUI
import Combine
import AVFoundation

// MARK: - 遊戲難度
enum Difficulty: String, CaseIterable, Identifiable, Codable {
    case easy = "簡單"
    case normal = "普通"
    case hard = "困難"
    var id: String { rawValue }
    var targetLifetime: TimeInterval { self == .easy ? 2.0 : (self == .normal ? 1.5 : 1.0) }
    var initialSize: CGFloat { self == .easy ? 80 : (self == .normal ? 70 : 60) }
}

// MARK: - 排行榜
struct ScoreRecord: Codable, Identifiable {
    var id = UUID()
    var score: Int
    var date: Date
    var difficulty: Difficulty
}

final class Leaderboard: ObservableObject {
    @Published var records: [ScoreRecord] = []
    private let key = "reactionRoyaleLeaderboard"
    init() { load() }
    func addRecord(score: Int, difficulty: Difficulty) {
        records.append(.init(score: score, date: Date(), difficulty: difficulty))
        records.sort { $0.score > $1.score }
        if records.count > 10 { records.removeLast() }
        save()
    }
    func bestScore(for difficulty: Difficulty) -> Int {
        records.filter { $0.difficulty == difficulty }.map(\.score).max() ?? 0
    }
    private func save() {
        if let data = try? JSONEncoder().encode(records) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
    private func load() {
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([ScoreRecord].self, from: data) {
            records = decoded
        }
    }
}

// MARK: - 音效
final class SoundManager {
    static let shared = SoundManager()
    private var players: [String: AVAudioPlayer] = [:]
    private var bgmPlayer: AVAudioPlayer?
    func playSound(named name: String) {
        if let p = players[name] { p.currentTime = 0; p.play(); return }
        if let url = Bundle.main.url(forResource: name, withExtension: nil),
           let p = try? AVAudioPlayer(contentsOf: url) {
            players[name] = p; p.play()
        }
    }
    func playBGM(named name: String, loop: Bool = true) {
        stopBGM()
        if let url = Bundle.main.url(forResource: name, withExtension: nil),
           let p = try? AVAudioPlayer(contentsOf: url) {
            p.numberOfLoops = loop ? -1 : 0
            p.volume = 0.2   // 🔉 降低 BGM 音量
            p.play()
            bgmPlayer = p
        }
    }
    func stopBGM() { bgmPlayer?.stop(); bgmPlayer = nil }
}

// MARK: - App 入口
struct ReactionRoyaleApp: App {
    var body: some Scene {
        WindowGroup {
            GameView()
                .environmentObject(Leaderboard())
                .onAppear { SoundManager.shared.playBGM(named: "bgm.mp3") }
                .onDisappear { SoundManager.shared.stopBGM() }
        }
    }
}

// MARK: - 主遊戲畫面（含開始前說明）
struct GameView: View {
    @EnvironmentObject var leaderboard: Leaderboard
    
    // 狀態
    @State private var difficulty: Difficulty = .normal
    @State private var isRunning = false
    @State private var paused = false
    @State private var showLeaderboard = false
    @State private var showGameOver = false
    
    @State private var score = 0
    @State private var combo = 0
    @State private var timeLeft: TimeInterval = 30
    
    @State private var targetPosition = CGPoint(x: 200, y: 400)
    @State private var targetToken = UUID()
    
    // 版面與計時
    let gameDuration: TimeInterval = 30
    let timer = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()
    
    // 預留 HUD/按鈕區，避免 🎯 重疊
    let topHUDHeight: CGFloat = 110
    let bottomBarHeight: CGFloat = 120
    
    @State private var playAreaSize: CGSize = .zero
    
    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black.ignoresSafeArea()
                
                VStack {
                    if !isRunning {
                        // —— 開始前頁 —— //
                        VStack(spacing: 20) {
                            Text("反應王者")
                                .font(.largeTitle.bold())
                                .foregroundColor(.white)
                            
                            Text("🎮 規則：\n- 點擊 🎯 得分並重生\n- 若逾時扣 1 分（🎯 不會移動）\n- 命中有連擊加成\n- 支援排行榜與難度切換")
                                .foregroundColor(.white)
                                .multilineTextAlignment(.leading)
                                .padding(.horizontal)
                            
                            VStack(alignment: .leading, spacing: 6) {
                                Text("🏆 最佳成績").font(.headline).foregroundColor(.yellow)
                                ForEach(Difficulty.allCases) { diff in
                                    Text("\(diff.rawValue)：\(leaderboard.bestScore(for: diff)) 分")
                                        .foregroundColor(.yellow)
                                }
                            }
                            
                            Text("選擇難度").foregroundColor(.white).font(.title2.bold())
                            
                            Picker("難度", selection: $difficulty) {
                                ForEach(Difficulty.allCases) { diff in
                                    Text(diff.rawValue).tag(diff)
                                }
                            }
                            .pickerStyle(.segmented)
                            .scaleEffect(1)
                            .padding()
                            
                            Button("開始遊戲") {
                                SoundManager.shared.playSound(named: "click.wav")
                                startGame(in: geo.size)
                            }
                            .padding()
                            .background(.red, in: Capsule())
                            .foregroundColor(.white)
                        }
                        .padding(.top, 40)
                        
                    } else {
                        // —— HUD —— //
                        VStack(spacing: 8) {
                            HStack {
                                Text("分數: \(score)")
                                Spacer()
                                Text("剩餘: \(Int(timeLeft))s")
                                Spacer()
                                Text("連擊: \(combo)")
                            }
                            .foregroundColor(.white)
                            
                            HStack {
                                Text("最佳 (\(difficulty.rawValue))：\(leaderboard.bestScore(for: difficulty))")
                                    .font(.footnote)
                                    .foregroundColor(.yellow)
                                Spacer()
                            }
                        }
                        .frame(height: topHUDHeight)
                        .padding(.horizontal)
                        
                        Spacer()
                        
                        if isRunning {
                            Text("🎯")
                                .font(.system(size: difficulty.initialSize))
                                .position(targetPosition)
                                .onTapGesture { hit(in: geo.size) }
                        }
                        
                        Spacer()
                        
                        HStack(spacing: 16) {
                            Button(isRunning ? (paused ? "繼續" : "暫停") : "開始") {
                                SoundManager.shared.playSound(named: "click.wav")
                                if isRunning { paused.toggle() } else { startGame(in: geo.size) }
                            }
                            .padding(.horizontal, 20).padding(.vertical, 12)
                            .background(.blue, in: Capsule())
                            .foregroundColor(.white)
                            
                            Button("排行榜") {
                                SoundManager.shared.playSound(named: "click.wav")
                                showLeaderboard.toggle()
                            }
                            .padding(.horizontal, 20).padding(.vertical, 12)
                            .background(.green, in: Capsule())
                            .foregroundColor(.white)
                        }
                        .frame(height: bottomBarHeight)
                        .padding(.bottom, 12)
                    }
                }
                
                // —— 排行榜 —— //
                if showLeaderboard {
                    VStack {
                        Text("排行榜").font(.title).padding()
                        List(leaderboard.records) { r in
                            Text("\(r.difficulty.rawValue) - \(r.score) 分 (\(r.date.formatted(date: .abbreviated, time: .shortened)))")
                        }
                        Button("關閉") { showLeaderboard = false }
                            .padding().background(.gray, in: Capsule()).foregroundColor(.white)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.ultraThinMaterial)
                }
                
                // —— 遊戲結束 —— //
                if showGameOver {
                    VStack(spacing: 16) {
                        Text("時間到！").font(.largeTitle.bold())
                        Text("本次分數：\(score)").font(.title2)
                        Text("最佳 (\(difficulty.rawValue))：\(leaderboard.bestScore(for: difficulty))")
                            .font(.headline).foregroundColor(.yellow)
                        HStack(spacing: 20) {
                            Button("再玩一次") {
                                SoundManager.shared.playSound(named: "click.wav")
                                startGame(in: geo.size); showGameOver = false
                            }
                            .padding().background(.blue, in: Capsule()).foregroundColor(.white)
                            Button("回開始頁") {
                                SoundManager.shared.playSound(named: "click.wav")
                                showGameOver = false; isRunning = false
                            }
                            .padding().background(.gray, in: Capsule()).foregroundColor(.white)
                        }
                    }
                    .padding()
                    .frame(maxWidth: 320)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
                    .shadow(radius: 10)
                }
            }
            .onAppear { playAreaSize = geo.size }
            .onChange(of: geo.size) { _, newValue in
                playAreaSize = newValue
            }
            .onReceive(timer) { _ in
                guard isRunning, !paused else { return }
                timeLeft = max(0, timeLeft - 0.1)
                if timeLeft <= 0 { endGame() }
            }
        }
    }
    
    // MARK: - 流程
    func startGame(in size: CGSize) {
        score = 0
        combo = 0
        timeLeft = gameDuration
        isRunning = true
        showGameOver = false
        spawnTarget(in: size)
    }
    
    func endGame() {
        isRunning = false
        leaderboard.addRecord(score: score, difficulty: difficulty)
        SoundManager.shared.playSound(named: "end.wav")
        showGameOver = true
    }
    
    // MARK: - 目標生成
    func spawnTarget(in size: CGSize) {
        let emojiSize = difficulty.initialSize
        let r = emojiSize / 2
        
        let left = r + 16
        let right = size.width - r - 16
        let top = topHUDHeight + r + 8
        let bottom = size.height - bottomBarHeight - r - 16
        
        if right <= left || bottom <= top {
            targetPosition = CGPoint(x: size.width/2, y: size.height/2)
        } else {
            let x = CGFloat.random(in: left...right)
            let y = CGFloat.random(in: top...bottom)
            targetPosition = CGPoint(x: x, y: y)
        }
        
        targetToken = UUID()
        let tokenAtCreation = targetToken
        DispatchQueue.main.asyncAfter(deadline: .now() + difficulty.targetLifetime) {
            if isRunning && !paused && tokenAtCreation == targetToken {
                score = max(0, score - 1)
                combo = 0
                SoundManager.shared.playSound(named: "miss.wav")
            }
        }
    }
    
    func hit(in size: CGSize) {
        score += 1 + combo
        combo += 1
        SoundManager.shared.playSound(named: "hit.wav")
        spawnTarget(in: size)
    }
}
