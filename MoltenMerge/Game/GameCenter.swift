import Foundation
import GameKit
import UIKit

// MARK: - Game Center friends-only leaderboard (MATCH 14)

/// Friends-only leaderboard via Game Center. No server board, no account
/// created by the game: Game Center is the device's own friends list, and
/// sign-in happens only if the player taps it in the Leaderboard screen —
/// never unprompted, never required to play. Everything degrades to the
/// local board (best score, daily best, streak) when Game Center is
/// unavailable or the player isn't signed in.
///
/// NOTE: the leaderboard ID must exist in App Store Connect before reports
/// land anywhere; until then submitScore simply fails silently and the
/// local board is the whole story.
@MainActor
final class GameCenterManager: NSObject, ObservableObject {
    static let shared = GameCenterManager()

    /// Must match the leaderboard created in App Store Connect exactly.
    let leaderboardID = "moltenmerge.bestscore"

    @Published private(set) var isAuthenticated = false
    /// Friends' entries for this week, best first. Empty until loaded.
    @Published private(set) var friendEntries: [FriendEntry] = []
    @Published private(set) var isLoadingFriends = false

    struct FriendEntry: Identifiable {
        let id: String
        let name: String
        let score: Int
        let isLocalPlayer: Bool
    }

    private var signInViewController: UIViewController?

    private override init() {
        super.init()
        GKLocalPlayer.local.authenticateHandler = { [weak self] viewController, error in
            Task { @MainActor [weak self] in
                guard let self else { return }
                // A view controller here means Game Center wants the player
                // to sign in. We hold it for the Leaderboard screen's
                // explicit sign-in button — never present it unprompted.
                self.signInViewController = viewController
                self.isAuthenticated = GKLocalPlayer.local.isAuthenticated
                if error != nil { self.isAuthenticated = false }
            }
        }
    }

    /// True when a sign-in sheet is available to present on demand.
    var canPresentSignIn: Bool { signInViewController != nil && !isAuthenticated }

    /// Presents the Game Center sign-in sheet. Only call from an explicit
    /// user tap in the Leaderboard screen.
    func presentSignIn() {
        guard let viewController = signInViewController,
              let root = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .flatMap(\.windows).first(where: \.isKeyWindow)?.rootViewController
        else { return }
        root.present(viewController, animated: true)
    }

    /// Presents the Game Center leaderboard UI. No-op when not signed in.
    func presentLeaderboard() {
        guard isAuthenticated,
              let root = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .flatMap(\.windows).first(where: \.isKeyWindow)?.rootViewController
        else { return }
        let viewController = GKGameCenterViewController(state: .leaderboards)
        viewController.gameCenterDelegate = self
        root.present(viewController, animated: true)
    }

    /// Reports a best score. No-op (and no error) when not signed in or
    /// offline — the local best is the source of truth either way.
    func reportBestScore(_ score: Int) {
        guard isAuthenticated, score > 0 else { return }
        GKLeaderboard.submitScore(score, context: 0, player: GKLocalPlayer.local,
                                  leaderboardIDs: [leaderboardID]) { _ in
            // Silent: a failed report never interrupts play.
        }
    }

    /// Loads this week's friends entries, best first. No-op when not
    /// signed in; leaves the previous entries in place on failure.
    func loadFriendsEntries() {
        guard isAuthenticated, !isLoadingFriends else { return }
        isLoadingFriends = true
        GKLeaderboard.loadLeaderboards(IDs: [leaderboardID]) { [weak self] leaderboards, _ in
            guard let self, let leaderboard = leaderboards?.first else {
                Task { @MainActor [weak self] in self?.isLoadingFriends = false }
                return
            }
            leaderboard.loadEntries(for: .friendsOnly, timeScope: .week,
                                    range: NSRange(location: 1, length: 25)) { [weak self] _, entries, _, _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isLoadingFriends = false
                    guard let entries else { return }
                    self.friendEntries = entries.map { entry in
                        FriendEntry(id: entry.player.gamePlayerID,
                                    name: entry.player.displayName,
                                    score: entry.score,
                                    isLocalPlayer: entry.player == GKLocalPlayer.local)
                    }.sorted { $0.score > $1.score }
                }
            }
        }
    }
}

extension GameCenterManager: GKGameCenterControllerDelegate {
    func gameCenterViewControllerDidFinish(_ gameCenterViewController: GKGameCenterViewController) {
        gameCenterViewController.dismiss(animated: true)
    }
}
