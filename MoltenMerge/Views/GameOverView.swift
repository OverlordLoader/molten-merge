import SwiftUI

/// Game-over overlay: score, best, rewarded-ad Continue (once per run), and
/// Play Again (which shows an interstitial first, only when one is due).
struct GameOverView: View {
    @ObservedObject var viewModel: GameViewModel
    @EnvironmentObject var ads: AdsManager
    @EnvironmentObject var store: StoreManager
    @State private var adUnavailable = false
    @State private var awaitingAd = false

    var body: some View {
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea()
            VStack(spacing: 16) {
                Text("GAME OVER")
                    .font(.system(size: 30, weight: .black, design: .rounded))
                    .foregroundColor(.white)

                if viewModel.isNewBest {
                    Text("NEW BEST!")
                        .font(.headline.weight(.bold))
                        .foregroundColor(Palette.best.swiftUIColor)
                }

                Text("\(viewModel.score)")
                    .font(.system(size: 56, weight: .bold, design: .rounded))
                    .foregroundColor(Palette.score.swiftUIColor)

                Text("Best \(viewModel.best)")
                    .font(.subheadline)
                    .foregroundColor(.white.opacity(0.7))

                // Everyone retains the same once-per-run Continue mechanic.
                // Remove Ads owners skip the ad, not the gameplay option.
                if !viewModel.continueUsed {
                    Button {
                        SoundManager.shared.play(.click)
                        if store.removeAds {
                            viewModel.continueAfterReward()
                            return
                        }
                        awaitingAd = true
                        ads.showRewarded { earned in
                            awaitingAd = false
                            if earned {
                                viewModel.continueAfterReward()
                            } else {
                                adUnavailable = true
                            }
                        }
                    } label: {
                        Label(store.removeAds ? "Continue" : "Continue — Watch Ad", systemImage: "play.rectangle.fill")
                            .font(.headline)
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background((store.removeAds || ads.rewardedReady) ? Palette.premium.swiftUIColor : .gray.opacity(0.5))
                            .cornerRadius(14)
                    }
                    .disabled((!store.removeAds && !ads.rewardedReady) || awaitingAd)

                    if adUnavailable && !store.removeAds {
                        Text("No ad available right now — check your connection.")
                            .font(.caption)
                            .foregroundColor(.white.opacity(0.7))
                    } else if !store.removeAds && !ads.rewardedReady {
                        Text("Reward ad unavailable. You can play again now.")
                            .font(.caption)
                            .foregroundColor(.white.opacity(0.6))
                    } else {
                        Text("Clears the top 3 rows. Once per run.")
                            .font(.caption)
                            .foregroundColor(.white.opacity(0.6))
                    }
                }

                Button {
                    awaitingAd = true
                    ads.showInterstitialIfDue {
                        awaitingAd = false
                        viewModel.restart()
                    }
                } label: {
                    Label("Play Again", systemImage: "arrow.counterclockwise")
                        .font(.headline)
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Palette.score.swiftUIColor)
                        .cornerRadius(14)
                }
                .disabled(awaitingAd)
            }
            .padding(28)
            .background(Color(white: 0.12))
            .cornerRadius(24)
            .overlay(
                RoundedRectangle(cornerRadius: 24)
                    .stroke(.white.opacity(0.15), lineWidth: 1)
            )
            .padding(.horizontal, 40)
        }
    }
}
