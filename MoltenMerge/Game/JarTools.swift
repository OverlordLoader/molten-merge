import Foundation

// MARK: - Earned jar tools (Package C)

/// Forge tools that change the board, never the score. Earned only by
/// playing, never bought, at most one of each per run. Unused tools are lost
/// when the run ends. Tools never touch the score multiplier: Shuffle may
/// cause physics merges afterwards, but those pay through the normal merge
/// path, exactly as if the orbs had landed that way.
///
/// Tool budget (Package F, delegated decision Dec 9 ~06:25 — Henry
/// delegated the question to Muse): ONE USE OF EACH TOOL PER RUN (max
/// 3 total — one Shuffle, one Swap, one Bomb). This OVERRIDES the
/// review's conservative one-activation-total reading (§4D). Reason:
/// each earned tool must be usable; one-total would let the common Swap
/// eat the budget early and leave the rare Prism+ Bomb earned-but-
/// unusable, wasting the rarity ladder. One-of-each keeps the rarity
/// (Bomb is rare because earning it is rare), keeps the WHEN decision,
/// and gives more earned-tool moments per run. The budget lives in
/// `maxUsesPerToolPerRun` below and is enforced in exactly one place
/// (GameViewModel.useTool, via toolUsesRemaining) — flip the constant
/// to tune it, never hard-code a count elsewhere.
enum JarTool: String, CaseIterable, Identifiable {
    case shuffle
    case swap
    case bomb

    var id: String { rawValue }

    /// Uses allowed per tool per run. See the budget note above.
    static let maxUsesPerToolPerRun = 1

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

    /// What the tool does (review §4D exact effects, Package F).
    /// Shown when a locked control is tapped, and in the HUD button.
    var detail: String {
        switch self {
        case .shuffle: return "Nudge every orb sideways — same tiers, same counts, no teleport."
        case .swap: return "Exchange the held orb with the next orb."
        case .bomb: return "Pick one orb to remove — no score, no blast damage."
        }
    }

    /// What earns this tool, at most once per run. Shown when a locked
    /// control is tapped.
    var earningRule: String {
        switch self {
        case .shuffle: return "Earn Shuffle by creating a Star."
        case .swap: return "Earn Swap by creating a Bloom."
        case .bomb: return "Earn Bomb with a Supernova (two Prisms)."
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
