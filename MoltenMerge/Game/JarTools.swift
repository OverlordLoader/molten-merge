import Foundation

// MARK: - Earned jar tools (Package C)

/// Forge tools that change the board, never the score. Earned only by
/// playing, never bought, at most one of each per run. Unused tools are lost
/// when the run ends. Tools never touch the score multiplier: Shuffle may
/// cause physics merges afterwards, but those pay through the normal merge
/// path, exactly as if the orbs had landed that way.
enum JarTool: String, CaseIterable, Identifiable {
    case shuffle
    case swap
    case bomb

    var id: String { rawValue }

    var name: String {
        switch self {
        case .shuffle: return "Shuffle"
        case .swap: return "Swap"
        case .bomb: return "Bomb"
        }
    }

    /// SF Symbol for the HUD button.
    var systemImage: String {
        switch self {
        case .shuffle: return "shuffle"
        case .swap: return "arrow.left.arrow.right"
        case .bomb: return "bolt.fill"
        }
    }

    var detail: String {
        switch self {
        case .shuffle: return "Re-settle the jar — every orb drops again."
        case .swap: return "Change the next orb to a different one."
        case .bomb: return "Clear the biggest orb in the jar."
        }
    }

    /// What earns this tool, at most once per run. Bomb is the rarest:
    /// only a Prism+ merge (a Supernova) earns it.
    static func earnedByMerge(creating tier: BlobTier) -> JarTool? {
        switch tier {
        case .bloom: return .swap
        case .star: return .shuffle
        default: return nil
        }
    }

    static func earnedBySupernova() -> JarTool { .bomb }
}
