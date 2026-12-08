# Remaining acceptance items — December 8, 2026

These are explicit limits, not verified release readiness. Source changes are independently reviewed through 2b4687b; final native execution is recorded in the verification report/PR.

- Swift 6 migration: GameViewModel is MainActor-isolated while MergeSceneDelegate has nonisolated synchronous requirements. The Xcode log reports warnings under current SWIFT_VERSION=5.0. Audit the SpriteKit delegate threading/isolation before changing language mode. Mutable entitlement snapshot captures have been removed in this branch.
- Minor visual behavior: switching Reduce Motion off does not restart shimmer on already-created nodes. Resize/relaunch reset combo and danger timing. Rejected save bytes are deliberately retained; the active save is overwritten by a valid checkpoint.
- Native integration tests exercise real gameplay methods and one real SpriteKit collision, plus process relaunch. Screenshots use seeded fixtures; there is no touch-driven XCTest journey in this project.
- UserDefaults run and revocation caches are not atomic ledgers; sudden process death can lose unflushed writes. Gameplay checkpoints are two seconds apart. Apple purchase transport and refund timing still need sandbox testing.
- Physical-device play/performance/audio/haptics/VoiceOver/largest Dynamic Type, live ad callbacks, actual StoreKit purchase/restore/refund flows, signed-archive privacy review and provider configuration remain unverified.
- Production AdMob IDs are unfinished; the signing workflow deliberately fails its production check. GitHub currently lists no release environments for the repository. App Store Connect/AdMob authenticated read-only access is unavailable through Codex/Muse. No credentials were accessed and no signing/upload occurred.


- Final visual recheck blocked: ee1760d UI fixes compile and all 55 native assertions pass in run 48044384723, but the 25-minute native step timed out before screenshots/evidence.json. Preserve partial results without calling the workflow successful. ARM run 48040616626 had zero steps due runner-capacity failure; one coordinated standard Intel fallback was used.
- Artistic acceptance: no approved gameplay mockup was found in Muse history. The richer proposed forge backdrop and animated merge spectacle remain unaccepted; generated HEAT/Guild/crafting/level systems are not existing VISION requirements.
