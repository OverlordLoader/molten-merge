// Add to the existing iOS target. No changes to the locked game backdrop,
// art catalogue, orb textures, or main HUD layout are required.
import SwiftUI
import UIKit
import AVFoundation
import SpriteKit

/// Use the same enabled predicate as the production SoundManager. This bank
/// deliberately does NOT manage AVAudioSession, preferences, or background audio.
final class OneDropAudioBank {
    private var players: [String: [AVAudioPlayer]] = [:]
    private let isEnabled: () -> Bool

    init(bundle: Bundle = .main, isEnabled: @escaping () -> Bool) {
        self.isEnabled = isEnabled
        for key in ["latch", "fall", "seat", "fuse", "chain"] {
            guard let url = bundle.url(forResource: "od-" + key, withExtension: "wav") else { continue }
            players[key] = (0..<3).compactMap { _ in
                guard let p = try? AVAudioPlayer(contentsOf: url) else { return nil }
                p.prepareToPlay()
                return p
            }
        }
    }

    var allSamplesLoaded: Bool {
        ["latch", "fall", "seat", "fuse", "chain"].allSatisfy {
            players[$0]?.count == 3
        }
    }

    func play(_ event: MergeScene.OneDropEvent, tier: BlobTier?) {
        guard isEnabled() else { stopAll(); return }
        let key: String
        switch event {
        case .tap: key = "latch"
        case .fall: key = "fall"
        case .seat: key = "seat"
        case .fuse: key = "fuse"
        case .chain: key = "chain"
        default: return
        }
        guard let pool = players[key], let p = pool.first(where: { !$0.isPlaying }) ?? pool.first else { return }
        p.currentTime = 0
        p.play()
    }

    func stopAll() {
        for p in players.values.flatMap({ $0 }) {
            p.stop()
            p.currentTime = 0
            p.prepareToPlay()
        }
    }
}

/// Apply to the existing Drop action, not a second redundant Drop control.
/// If the painted kit has the approved primary plate texture, pass that art.
/// This fallback draws a fitted bronze plate, not a replacement game layout.
struct OneDropForgePlateStyle: ButtonStyle {
    var plate: UIImage? = nil
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduced

    func makeBody(configuration: Configuration) -> some View {
        let down = configuration.isPressed && enabled
        let travel: CGFloat = down && !reduced ? 3 : 0
        return ZStack {
            RoundedRectangle(cornerRadius: 13)
                .fill(Color(red: 0.26, green: 0.095, blue: 0.038))
                .offset(y: 5)
                .shadow(color: .black.opacity(0.65), radius: 3, x: 0, y: 4)
            ZStack {
                if let plate {
                    Image(uiImage: plate)
                        .resizable(capInsets: EdgeInsets(top: 12, leading: 18, bottom: 12, trailing: 18))
                } else {
                    RoundedRectangle(cornerRadius: 13)
                        .fill(LinearGradient(colors: [
                            Color(red: 1, green: 0.86, blue: 0.54),
                            Color(red: 0.86, green: 0.45, blue: 0.12),
                            Color(red: 0.69, green: 0.25, blue: 0.055)
                        ], startPoint: .top, endPoint: .bottom))
                        .overlay(RoundedRectangle(cornerRadius: 13)
                            .strokeBorder(Color(red: 0.99, green: 0.78, blue: 0.40), lineWidth: 1.5))
                        .overlay(RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(Color.black.opacity(0.25), lineWidth: 1)
                            .padding(4))
                }
                configuration.label
                    .font(.system(size: 17, weight: .heavy, design: .rounded))
                    .foregroundStyle(Color(red: 0.24, green: 0.08, blue: 0.03))
                    .shadow(color: .white.opacity(0.35), radius: 0, y: 1)
                    .padding(.horizontal, 22)
            }
            .clipShape(RoundedRectangle(cornerRadius: 13))
            .brightness(down ? -0.12 : 0)
            .saturation(enabled ? 1 : 0.40)
            .opacity(enabled ? 1 : 0.70)
            .offset(y: travel)
        }
        .frame(minHeight: 48)
        .contentShape(Rectangle())
        .animation(reduced ? nil : .easeOut(duration: 0.08), value: down)
    }
}

/// Isolated playable practice board. Instantiate a NEW model/scene;
/// never hand the model an existing real run (stage resets the board).
/// Host supplies the locked kit backdrop/chrome, mounts model.scene in
/// SpriteView, and presents OneDropTrialControls beneath it.
final class OneDropTrialModel: ObservableObject {
    let scene: MergeScene
    let bank: OneDropAudioBank
    @Published private(set) var attempted = false
    @Published private(set) var ready = false
    @Published private(set) var result = "Two columns match. Which makes a blue Flame?"
    @Published private(set) var trace: [String] = []
    private var lanes: [CGFloat] = []
    private var trialID: UInt64?
    private var fusions = 0
    private var chained = false

    init(size: CGSize, variant: LevelVariant = .classic, isSoundEnabled: @escaping () -> Bool) {
        scene = MergeScene(size: size)
        bank = OneDropAudioBank(isEnabled: isSoundEnabled)
        scene.scaleMode = .aspectFit
        scene.designVariant = variant
        scene.theme = variant.theme
        scene.reduceMotion = UIAccessibility.isReduceMotionEnabled
        // No persistent gameDelegate: practice is separate from XP,
        // saved runs, purchases and score reporting.
        if bank.allSamplesLoaded {
            scene.oneDropAudio = { [weak bank = bank] event, tier in bank?.play(event, tier: tier) }
        }
        scene.oneDropAvailabilityChanged = { [weak self] value in self?.ready = value }
        scene.oneDropEvent = { [weak self] e, id, point in
            guard let self else { return }
            self.trace.append("\(self.scene.oneDropFrame) \(e.rawValue) id=\(id.map { String($0) } ?? "-") x=\(point.x) y=\(point.y)")
            if e == .tap { self.trialID = id }
            guard id == self.trialID, self.attempted else { return }
            switch e {
            case .fuse:
                self.fusions += 1
                self.result = "Spark + Spark → Ember"
            case .chain:
                self.chained = true
                self.result = "Chain! Ember + Ember → blue Flame."
            case .settle:
                if self.chained { self.result = "Chain complete — two merges in one drop." }
                else if self.fusions > 0 { self.result = "One merge. Try the Spark above an Ember." }
                else { self.result = "No match. Look for another Spark." }
            default: break
            }
        }
        restart()
    }

    func choose(_ lane: Int) {
        guard ready, !attempted, lanes.indices.contains(lane) else { return }
        attempted = true
        result = "Watch the landing."
        if !scene.tapDrop(atX: lanes[lane]) {
            attempted = false
            result = "Wait for the claw."
        }
    }

    func restart(feel: MergeScene.DropFeel? = nil) {
        scene.cancelOneDrop()
        bank.stopAll()
        if let feel { scene.dropFeel = feel }
        attempted = false
        fusions = 0
        chained = false
        trialID = nil
        trace = []
        lanes = scene.stageOneDropTrial()
        ready = scene.oneDropReady
        result = "Two columns match. Which makes a blue Flame?"
    }
}

struct OneDropTrialControls: View {
    @ObservedObject var model: OneDropTrialModel
    var plate: UIImage? = nil
    var body: some View {
        VStack(spacing: 9) {
            Text(model.result)
                .font(.system(size: 15, weight: .semibold))
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.updatesFrequently)
            HStack(spacing: 8) {
                ForEach(0..<3) { lane in
                    Button { model.choose(lane) } label: {
                        Text(["Left", "Center", "Right"][lane]).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(OneDropForgePlateStyle(plate: plate))
                    .disabled(!model.ready || model.attempted)
                }
            }
            HStack {
                Button("A · Crisp") { model.restart(feel: .crisp) }
                Spacer()
                Button("Retry") { model.restart() }
                Spacer()
                Button("B · Heavy") { model.restart(feel: .heavy) }
            }
            .font(.system(size: 13, weight: .semibold))
        }
    }
}
