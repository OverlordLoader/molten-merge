import SwiftUI
import SpriteKit

/// Bridges the SpriteKit scene and SwiftUI. Owns score/best/run state and
/// forwards taps into the scene. All scene callbacks arrive on the main thread.
@MainActor
final class GameViewModel: ObservableObject, MergeSceneDelegate {
    @Published var recoveryNotice: String?
    @Published var score = 0
    @Published var best: Int
    @Published var currentTier: BlobTier = .spark
    @Published var nextTier: BlobTier = .droplet
    /// Live cascade multiplier: 1 = single merge, 2+ = chain, 0 = no chain.
    @Published var combo = 0
    /// Lifetime named milestones (first Prism / Supernova / score targets).
    /// Never resets on restart; persists one boolean per milestone.
    @Published var achievedMilestones: Set<ScoreMilestone> = []
    @Published var isGameOver = false
    @Published var isNewBest = false
    @Published var showSettings = false {
        didSet { updateSuspension(); saveRun() }
    }
    @Published var appActive = true
    private let defaults: UserDefaults
    private let saveKey = "moltenmerge.run.v1"
    private var pendingSnapshot: RunSnapshot?
    @Published var continueUsed = false

    private var scene: MergeScene?
    private var sceneSize: CGSize = .zero

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        best = defaults.integer(forKey: MergeGame.bestScoreKey)
        achievedMilestones = Set(ScoreMilestone.allCases.filter { defaults.bool(forKey: $0.persistenceKey) })
        if let data = defaults.data(forKey: saveKey),
           let saved = try? JSONDecoder().decode(RunSnapshot.self, from: data), saved.isValid {
            pendingSnapshot = saved
            score = saved.score
            isGameOver = saved.gameOver
            continueUsed = saved.continueUsed
            isNewBest = saved.isNewBest
            currentTier = saved.current
            nextTier = saved.next
        } else if let data = defaults.data(forKey: saveKey) {
            defaults.set(data, forKey: "moltenmerge.run.rejected")
            recoveryNotice = "Your last run could not be restored. Your best score and preferences are safe. A new run is ready."
        }
    }

    func setAppActive(_ active: Bool) {
        appActive = active
        updateSuspension()
        if !active { saveRun() }
    }

    private func updateSuspension() {
        scene?.setSuspended(showSettings || !appActive)
    }

    func saveRun() {
        guard let scene else { return }
        let saved = scene.snapshot(continueUsed: continueUsed, isNewBest: isNewBest)
        if saved.isValid, let data = try? JSONEncoder().encode(saved) {
            defaults.set(data, forKey: saveKey)
        }
    }

    /// Returns the (cached) scene for this view size, creating it on first call.
    func scene(for size: CGSize) -> MergeScene {
        if let scene {
            if sceneSize != size {
                scene.resizePreservingRun(to: size)
                sceneSize = size
            }
            return scene
        }
        let scene = MergeScene(size: size)
        scene.scaleMode = .resizeFill
        scene.theme = StoreManager.shared.selectedTheme
        self.scene = scene
        self.sceneSize = size
        scene.prepareIfNeeded()
        if let saved = pendingSnapshot {
            scene.restore(saved)
            isNewBest = saved.isNewBest
            pendingSnapshot = nil
        }
        scene.gameDelegate = self
        updateSuspension()
        return scene
    }

    /// Drops a blob at a SwiftUI view point (origin top-left).
    func drop(at point: CGPoint, in size: CGSize) {
        guard !isGameOver, !showSettings, appActive else { return }
        scene?.dropBlob(atX: point.x)
    }

    /// Moves the drop guide line without dropping (drag-aim).
    func aim(at point: CGPoint, in size: CGSize) {
        guard !isGameOver, !showSettings, appActive else { return }
        scene?.setAimX(point.x)
    }

    /// Records a lifetime milestone the first time it happens. Persists
    /// immediately; restart never clears it.
    func markMilestone(_ milestone: ScoreMilestone) {
        guard !achievedMilestones.contains(milestone) else { return }
        achievedMilestones.insert(milestone)
        defaults.set(true, forKey: milestone.persistenceKey)
    }

    /// Next unachieved target, in spec order, or nil when all are cleared.
    var nextMilestone: ScoreMilestone? {
        ScoreMilestone.allCases.first { !achievedMilestones.contains($0) }
    }

    func applyTheme(_ theme: BlobTheme) {
        scene?.applyTheme(theme)
    }

    func restart() {
        score = 0
        isNewBest = false
        isGameOver = false
        continueUsed = false
        SoundManager.shared.play(.click)
        Haptics.selection()
        scene?.reset()
        updateSuspension()
        saveRun()
    }

    func continueAfterReward() {
        guard isGameOver, !continueUsed else { return }
        continueUsed = true
        isGameOver = false
        scene?.resumeByClearingTopRows()
        updateSuspension()
        saveRun()
    }

    // MARK: - MergeSceneDelegate

    func mergeScene(_ scene: MergeScene, didChangeScore score: Int) {
        if self.score != score { self.score = score }
        if score > best {
            best = score
            isNewBest = true
            defaults.set(best, forKey: MergeGame.bestScoreKey)
        }
        // Score milestones unlock on one run's score reaching the target.
        for milestone in ScoreMilestone.allCases {
            if let target = milestone.scoreTarget, score >= target {
                markMilestone(milestone)
            }
        }
    }

    func mergeScene(_ scene: MergeScene, didChangeTiers current: BlobTier, next: BlobTier) {
        if currentTier != current { currentTier = current }
        if nextTier != next { nextTier = next }
    }

    func mergeScene(_ scene: MergeScene, didChangeCombo combo: Int) {
        if self.combo != combo { self.combo = combo }
    }

    func mergeScene(_ scene: MergeScene, didReachMilestone milestone: ScoreMilestone) {
        markMilestone(milestone)
    }

    func mergeSceneCheckpoint(_ scene: MergeScene) { saveRun() }

    func mergeSceneDidEnd(_ scene: MergeScene) {
        isGameOver = true
        if !AcceptanceMode.enabled {
            AdsManager.shared.recordGameOver()
            // A due interstitial shows now, while the run is over — never
            // mid-run, and never gating the Play Again tap (MATCH 5: the
            // restart itself is one instant tap, no ad wait).
            AdsManager.shared.showInterstitialIfDue {}
        }
        saveRun()
    }
}

// MARK: - Game view

struct GameView: View {
    @StateObject var viewModel: GameViewModel
    @State private var accessibleDropPosition: CGFloat = 0.5
    @EnvironmentObject var store: StoreManager
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .top) {
                SpriteView(scene: viewModel.scene(for: geo.size))
                    .onTapGesture { location in
                        viewModel.drop(at: location, in: geo.size)
                    }
                    .gesture(
                        DragGesture(minimumDistance: 12)
                            .onChanged { value in
                                viewModel.aim(at: value.location, in: geo.size)
                            }
                            .onEnded { value in
                                viewModel.drop(at: value.location, in: geo.size)
                            }
                    )
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Glass jar")
                    .accessibilityValue("Drop \(viewModel.currentTier.name), next \(viewModel.nextTier.name), position \(Int(accessibleDropPosition * 100)) percent")
                    .accessibilityHint("Swipe up or down to aim. Double tap to drop.")
                    .accessibilityAdjustableAction { direction in
                        switch direction {
                        case .increment: accessibleDropPosition = min(1, accessibleDropPosition + 0.1)
                        case .decrement: accessibleDropPosition = max(0, accessibleDropPosition - 0.1)
                        @unknown default: break
                        }
                        viewModel.aim(at: CGPoint(x: geo.size.width * accessibleDropPosition, y: 0), in: geo.size)
                    }
                    .accessibilityAction {
                        let point = CGPoint(x: geo.size.width * accessibleDropPosition, y: 0)
                        viewModel.aim(at: point, in: geo.size)
                        viewModel.drop(at: point, in: geo.size)
                    }
                HUDView(viewModel: viewModel)
                VStack {
                    Spacer()
                    Text("Tap to drop · Match two to merge")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.75))
                        .padding(.bottom, 24)
                        .allowsHitTesting(false)
                }
            }
            .onAppear {
                let scene = viewModel.scene(for: geo.size)
                scene.reduceMotion = reduceMotion
                let saved = scene.snapshot(continueUsed: viewModel.continueUsed, isNewBest: viewModel.isNewBest)
                viewModel.currentTier = saved.current
                viewModel.nextTier = saved.next
            }
            .onChange(of: reduceMotion) { _, value in
                viewModel.scene(for: geo.size).reduceMotion = value
            }
        }
        .background(Color.black.ignoresSafeArea())
        .onChange(of: scenePhase) { _, phase in
            viewModel.setAppActive(phase == .active)
        }
        .task {
            #if DEBUG
            if AcceptanceMode.enabled { await NativeAcceptance.run(viewModel: viewModel) }
            #endif
        }
        .alert("Run recovery", isPresented: Binding(
            get: { viewModel.recoveryNotice != nil },
            set: { if !$0 { viewModel.recoveryNotice = nil } }
        )) {
            Button("OK") { viewModel.recoveryNotice = nil }
        } message: {
            Text(viewModel.recoveryNotice ?? "")
        }
        .sheet(isPresented: $viewModel.showSettings) {
            SettingsView()
        }
        .onChange(of: store.selectedThemeID) { _, newValue in
            if let theme = BlobTheme(rawValue: newValue) {
                viewModel.applyTheme(theme)
            }
        }
        .overlay {
            if viewModel.isGameOver {
                GameOverView(viewModel: viewModel)
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: viewModel.isGameOver)
    }
}

// MARK: - HUD

private struct HUDView: View {
    @ObservedObject var viewModel: GameViewModel
    @EnvironmentObject var store: StoreManager
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("SCORE")
                    .font(.caption2.weight(.semibold))
                    .foregroundColor(Palette.score.swiftUIColor)
                Text("\(viewModel.score)")
                    .font(.system(.largeTitle, design: .rounded, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .foregroundColor(.white)
                    .contentTransition(.numericText())
                HStack(spacing: 4) {
                    Text("BEST")
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(.white.opacity(0.55))
                    Text("\(viewModel.best)")
                        .font(.caption.weight(.bold))
                        .foregroundColor(Palette.best.swiftUIColor)
                }
                // Visible cascade multiplier: climbs mid-cascade (x2, x3…)
                // and falls back when the chain window lapses.
                if viewModel.combo >= 2 {
                    HStack(spacing: 4) {
                        Image(systemName: "flame.fill")
                        Text("CHAIN ×\(viewModel.combo)")
                    }
                    .font(.caption.weight(.black))
                    .foregroundColor(Palette.best.swiftUIColor)
                    .transition(.scale.combined(with: .opacity))
                }
                // Next named target, so the run always has something to aim at.
                if let next = viewModel.nextMilestone {
                    Text("TARGET \(next.title.uppercased())")
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(.white.opacity(0.55))
                        .lineLimit(1)
                }
            }
            .animation(.easeInOut(duration: 0.15), value: viewModel.combo)
            Spacer()
            VStack(spacing: 4) {
                Text("DROP / NEXT")
                    .font(.caption2.weight(.semibold))
                    .foregroundColor(.white.opacity(0.55))
                HStack(spacing: 6) {
                    BlobPreviewView(tier: viewModel.currentTier,
                                    theme: store.selectedTheme, size: 54).equatable()
                    BlobPreviewView(tier: viewModel.nextTier,
                                    theme: store.selectedTheme, size: 34).equatable()
                }
            }
            Button {
                SoundManager.shared.play(.click)
                Haptics.selection()
                viewModel.showSettings = true
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.title2)
                    .foregroundColor(.white.opacity(0.9))
                    .padding(10)
                    .background(.white.opacity(0.12))
                    .clipShape(Circle())
            }
            .accessibilityLabel("Settings")
            .padding(.top, 2)
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
    }
}

// MARK: - Blob preview (tiny SpriteKit scene reusing the real renderer)

struct BlobPreviewView: View, Equatable {
    let tier: BlobTier
    let theme: BlobTheme
    let size: CGFloat

    var body: some View {
        SpriteView(scene: makeScene(), options: [.allowsTransparency])
            .frame(width: size, height: size)
            .clipShape(Circle())
    }

    private func makeScene() -> SKScene {
        let scene = SKScene(size: CGSize(width: size, height: size))
        scene.scaleMode = .resizeFill
        scene.backgroundColor = .clear
        let node = GlassRenderer.mergeBlobNode(radius: size * 0.30, tier: tier, theme: theme)
        node.position = CGPoint(x: size / 2, y: size / 2)
        scene.addChild(node)
        return scene
    }
}
