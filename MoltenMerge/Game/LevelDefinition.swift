import Foundation

// MARK: - Level / event authoring (r23 phase B)
//
// A level is DATA: one JSON file per level in the bundled
// `Levels/` folder (a folder reference in the Xcode project, so
// adding a level file needs no Swift and no project edit — the
// catalog scans the folder at launch). Applying a level in
// production (Forge sheet level list, or a persisted selection
// restored at launch) sets the run's theme, event banner, mode
// label, target, drop weights, tool rules, timer rule and chain
// parameters in the actual run — GameViewModel.applyLevel is the
// single apply path; DEBUG staging never bypasses it for rules.
//
// Schema (every bundled file carries every field):
//   id            stable slug, unique across the folder
//   name          display name (Forge list, pause overlay)
//   theme         BlobTheme raw value (classic / moltenGold /
//                 frostbite / sakura / nebula / emberflare)
//   eventBanner   true = forge_banner_event cloth
//   bannerText    run-context banner label (recorded; the
//                 painted cloth carries the emblem, no lettering)
//   modeLabel     HUD mode segment label (RUSH / FEVER / ...)
//   target        {type: score|tier|chain|none, value, tier}
//   dropWeights   per droppable tier (spark/ember/flame/ruby);
//                 omitted tiers weigh 0, weights normalize
//   tools         per tool {available, startingCount, maxUses}
//   timer         {mode: untimed|countdown, seconds}
//   chain         {comboWindowSeconds, heatThreshold,
//                  maxMultiplier (null = uncapped)}
//   furnaceIntensity  backdrop glow 0...1 (optional)
//   accentHex / bannerTintHex  palette overrides "#RRGGBB"
//                 (optional; text/glow only — painted PNGs keep
//                 their painted colours)
//
// Safety: a file that fails to decode or validate is skipped;
// an unknown/missing level id falls back to Classic (bundled
// classic.json, or the built-in mirror below if even that is
// missing/invalid). Invalid data can never crash or wedge a run.
//
// Classic is the default run: its theme follows the player's
// equipped theme cosmetic (the level pins rules, not the skin).
// Every other level pins its theme for the run. Rush/FEVER stay
// untimed unless a level's timer data says countdown.

struct LevelDefinition: Codable, Equatable, Identifiable {
    struct Target: Codable, Equatable {
        /// "score" | "tier" | "chain" | "none"
        var type: String
        /// Score or chain value (nil for tier/none).
        var value: Int?
        /// Tier key for type == "tier" (e.g. "prism").
        var tier: String?
    }

    struct ToolRule: Codable, Equatable {
        /// False = the tool cannot be earned or used this level.
        var available: Bool
        /// Uses granted at run start (earned before first drop).
        var startingCount: Int
        /// Total uses allowed per run (earned + starting).
        var maxUses: Int

        static let standard = ToolRule(
            available: true, startingCount: 0,
            maxUses: JarTool.maxUsesPerToolPerRun)
        static let unavailable = ToolRule(
            available: false, startingCount: 0, maxUses: 0)
    }

    struct TimerRule: Codable, Equatable {
        /// "untimed" | "countdown"
        var mode: String
        /// Countdown length in seconds (countdown only).
        var seconds: Double?

        static let untimed = TimerRule(mode: "untimed", seconds: nil)
    }

    struct ChainRule: Codable, Equatable {
        var comboWindowSeconds: Double
        var heatThreshold: Int
        /// Cap on the chain score multiplier; nil = uncapped
        /// (the shipped behaviour: points scale with combo).
        var maxMultiplier: Int?

        static let standard = ChainRule(
            comboWindowSeconds: MergeGame.comboWindow,
            heatThreshold: MergeGame.chainHeatThreshold,
            maxMultiplier: nil)
    }

    var id: String
    var name: String
    var theme: String
    var eventBanner: Bool
    var bannerText: String
    var modeLabel: String
    var target: Target
    var dropWeights: [String: Double]
    var tools: [String: ToolRule]
    var timer: TimerRule
    var chain: ChainRule
    var furnaceIntensity: Double?
    var accentHex: String?
    var bannerTintHex: String?

    // MARK: Resolved values

    var blobTheme: BlobTheme? { BlobTheme(rawValue: theme) }

    /// Tier keys accepted in JSON (droppable + target tiers).
    static let tierKeys: [String: BlobTier] = [
        "spark": .spark, "ember": .ember, "flame": .flame,
        "ruby": .ruby, "star": .star, "violet": .star,
        "prism": .prism,
    ]

    /// Normalized drop table, droppable tiers only, tier order.
    var dropWeightTable: [(tier: BlobTier, weight: Double)] {
        let raw: [(BlobTier, Double)] = dropWeights.compactMap {
            key, weight in
            guard let tier = Self.tierKeys[key],
                  tier.rawValue <= BlobTier.ruby.rawValue,
                  weight > 0 else { return nil }
            return (tier, weight)
        }.sorted { $0.0.rawValue < $1.0.rawValue }
        let total = raw.reduce(0) { $0 + $1.1 }
        guard total > 0 else { return BlobTier.dropWeights }
        return raw.map { (tier: $0.0, weight: $0.1 / total) }
    }

    /// Tier for a uniform roll in [0, 1) under this level's mix.
    func dropTier(forRoll roll: Double) -> BlobTier {
        var cumulative = 0.0
        for entry in dropWeightTable {
            cumulative += entry.weight
            if roll < cumulative { return entry.tier }
        }
        return dropWeightTable[dropWeightTable.count - 1].tier
    }

    func toolRule(for tool: JarTool) -> ToolRule {
        tools[tool.rawValue] ?? .unavailable
    }

    var targetTier: BlobTier? {
        target.type == "tier"
            ? target.tier.flatMap { Self.tierKeys[$0] } : nil
    }

    var isTimed: Bool { timer.mode == "countdown" }
    var timeLimit: TimeInterval? {
        isTimed ? timer.seconds : nil
    }

    /// Human target line for the pause overlay / Forge list.
    var targetText: String {
        switch target.type {
        case "score": return "Score \(target.value ?? 0)"
        case "chain": return "Chain ×\(target.value ?? 0)"
        case "tier":
            return "Create a \(targetTier?.name ?? "Prism")"
        default: return "Endless"
        }
    }

    /// "#RRGGBB" -> 0xRRGGBB, nil when malformed/absent.
    static func hexValue(_ string: String?) -> UInt32? {
        guard var string else { return nil }
        if string.hasPrefix("#") { string.removeFirst() }
        guard string.count == 6,
              let value = UInt32(string, radix: 16) else { return nil }
        return value
    }

    // MARK: Validation

    /// True when every field is inside the supported contract.
    /// Anything else is rejected whole (never half-applied).
    var isValid: Bool {
        guard !id.isEmpty,
              id.allSatisfy({ $0.isLowercase || $0.isNumber || $0 == "-" }),
              !name.isEmpty, blobTheme != nil,
              !modeLabel.isEmpty, modeLabel.count <= 8,
              (furnaceIntensity ?? 0.75) >= 0,
              (furnaceIntensity ?? 0.75) <= 1,
              accentHex == nil || Self.hexValue(accentHex) != nil,
              bannerTintHex == nil
                || Self.hexValue(bannerTintHex) != nil
        else { return false }
        // Target: known type with its required payload.
        switch target.type {
        case "none": break
        case "score", "chain":
            guard let value = target.value, value > 0 else {
                return false
            }
        case "tier":
            guard targetTier != nil else { return false }
        default: return false
        }
        // Drops: droppable tiers only, finite non-negative
        // weights, at least one positive (Star/Prism stay
        // merge-only — that is the whole game).
        var positive = 0.0
        for (key, weight) in dropWeights {
            guard let tier = Self.tierKeys[key],
                  tier.rawValue <= BlobTier.ruby.rawValue,
                  weight.isFinite, weight >= 0 else { return false }
            positive += weight
        }
        guard positive > 0 else { return false }
        // Tools: every tool ruled, counts coherent.
        for tool in JarTool.allCases {
            guard let rule = tools[tool.rawValue] else { return false }
            guard rule.startingCount >= 0, rule.maxUses >= 0,
                  rule.startingCount <= rule.maxUses,
                  rule.maxUses <= 9 else { return false }
            if rule.available {
                guard rule.maxUses >= 1 else { return false }
            } else {
                guard rule.startingCount == 0,
                      rule.maxUses == 0 else { return false }
            }
        }
        // Timer: untimed, or a sane countdown.
        switch timer.mode {
        case "untimed": break
        case "countdown":
            guard let seconds = timer.seconds,
                  seconds >= 30, seconds <= 3600 else { return false }
        default: return false
        }
        // Chain: window/threshold inside playable bounds.
        guard chain.comboWindowSeconds >= 0.5,
              chain.comboWindowSeconds <= 5,
              chain.heatThreshold >= 2,
              chain.heatThreshold <= 20,
              (chain.maxMultiplier ?? 1) >= 1 else { return false }
        return true
    }

    /// Built-in Classic mirror: the fallback when classic.json
    /// is missing or invalid. Weights/rules equal the shipped
    /// production constants, so fallback play is Classic play.
    static let classicFallback = LevelDefinition(
        id: "classic", name: "Classic Forge", theme: "classic",
        eventBanner: false, bannerText: "MOLTEN\nFORGE",
        modeLabel: "RUSH",
        target: Target(type: "none", value: nil, tier: nil),
        dropWeights: ["spark": 0.22, "ember": 0.28,
                      "flame": 0.26, "ruby": 0.24],
        tools: ["shuffle": .standard, "swap": .standard,
                "bomb": .standard],
        timer: .untimed, chain: .standard,
        furnaceIntensity: nil, accentHex: nil, bannerTintHex: nil)
}

// MARK: - Catalog

/// The bundled level catalog: every valid JSON file in the
/// app bundle's `Levels/` folder, sorted Classic first then by
/// name. Invalid files are skipped, never fatal.
enum LevelCatalog {
    /// Decodes one level file's data; nil when malformed or
    /// outside the schema contract.
    static func decode(_ data: Data) -> LevelDefinition? {
        guard let level = try? JSONDecoder().decode(
                LevelDefinition.self, from: data),
              level.isValid else { return nil }
        return level
    }

    /// Loads every valid level JSON in a directory. Duplicate
    /// ids keep the first file (sorted by filename).
    static func load(from directory: URL) -> [LevelDefinition] {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil)) ?? []
        var seen: Set<String> = []
        var levels: [LevelDefinition] = []
        for file in files
            .filter({ $0.pathExtension.lowercased() == "json" })
            .sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            guard let data = try? Data(contentsOf: file),
                  let level = decode(data),
                  seen.insert(level.id).inserted else { continue }
            levels.append(level)
        }
        return sorted(levels)
    }

    static func sorted(_ levels: [LevelDefinition]) -> [LevelDefinition] {
        levels.sorted {
            if ($0.id == "classic") != ($1.id == "classic") {
                return $0.id == "classic"
            }
            return $0.name < $1.name
        }
    }

    /// Bundled catalog (cached; the folder ships in the app).
    static let bundled: [LevelDefinition] = {
        if let folder = Bundle.main.url(
            forResource: "Levels", withExtension: nil) {
            let levels = load(from: folder)
            if !levels.isEmpty { return levels }
        }
        // Folder-reference fallback: loose JSON resources.
        let urls = Bundle.main.urls(
            forResourcesWithExtension: "json",
            subdirectory: "Levels") ?? []
        var seen: Set<String> = []
        let levels = urls.compactMap { url -> LevelDefinition? in
            guard let data = try? Data(contentsOf: url),
                  let level = decode(data),
                  seen.insert(level.id).inserted else { return nil }
            return level
        }
        return levels.isEmpty ? [.classicFallback] : sorted(levels)
    }()

    /// Level by id; unknown/missing ids fall back to Classic.
    static func level(id: String?,
                      in catalog: [LevelDefinition] = bundled)
        -> LevelDefinition {
        if let id, let match = catalog.first(where: { $0.id == id }) {
            return match
        }
        return catalog.first(where: { $0.id == "classic" })
            ?? .classicFallback
    }
}
