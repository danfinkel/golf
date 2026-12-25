import SwiftUI
#if canImport(DeclaredAgeRange)
import DeclaredAgeRange
#endif

/// Asks the App Store for the golfer's age range where the law requires it,
/// such as Texas's SB 2420, each time the app opens. Everywhere else it asks
/// nothing: California's law, for one, bars requests that aren't needed.
///
/// Only one thing is kept, on this phone: whether they're old enough for the
/// Feed. When the range can't be had, the Feed asks for a birthday instead.
///
/// The first App Store version has no earlier version to differ from. A later
/// update that counts as a significant change (a new age rating, say) also
/// has to ask parents again, with Apple's SignificantAppUpdateTopic.
struct AppAgeCheck: ViewModifier {
    func body(content: Content) -> some View {
        #if canImport(DeclaredAgeRange)
        if #available(iOS 26.2, *) {
            content.modifier(AgeRangeRequest())
        } else {
            content
        }
        #else
        content
        #endif
    }
}

#if canImport(DeclaredAgeRange)
@available(iOS 26.2, *)
private struct AgeRangeRequest: ViewModifier {
    @Environment(\.requestAgeRange) private var requestAgeRange

    func body(content: Content) -> some View {
        content.task {
            // After the splash: the system may show its own sheet.
            try? await Task.sleep(for: .seconds(1.5))
            await check()
        }
    }

    private func check() async {
        do {
            guard try await isRequired() else { return }
            guard case .sharing(let range) = try await requestAgeRange(ageGates: 13, 16, 18) else { return }
            // No lower bound means younger than the first gate.
            FeedAgeStore.save(oldEnough: (range.lowerBound ?? 0) >= 13)
        } catch {
            // Offline, or no Apple Account: ask again next time the app opens.
        }
    }

    private func isRequired() async throws -> Bool {
        if #available(iOS 26.4, *) {
            return try await AgeRangeService.shared.requiredRegulatoryFeatures.contains(.declaredAgeRangeRequired)
        }
        return try await AgeRangeService.shared.isEligibleForAgeFeatures
    }
}
#endif
