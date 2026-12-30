import SwiftUI
import UIKit

/// What the person said about the free check saved on this device.
enum GuestCheckAnswer: Equatable, Sendable {
    case mine
    case notMine
    /// The question could not be shown. Nothing is decided; ask again later.
    case unanswered
}

@MainActor
protocol GuestCheckOwnerPrompting: AnyObject {
    func ask() async -> GuestCheckAnswer
}

/// Asks "Is the resume check on this device yours?" after sign-in.
///
/// Shown in its own window: the sign-in sheet closes at the same moment, and
/// anything on that sheet, or on the screen under it, would close with it or never open.
@MainActor
final class GuestCheckOwnerPrompt: GuestCheckOwnerPrompting {
    private var window: UIWindow?
    private var continuation: CheckedContinuation<GuestCheckAnswer, Never>?
    private var sceneObserver: (any NSObjectProtocol)?

    func ask() async -> GuestCheckAnswer {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard window == nil,
              let scene = scenes.first(where: { $0.activationState == .foregroundActive })
                ?? scenes.first(where: { $0.activationState == .foregroundInactive }) else {
            return .unanswered
        }
        return await withCheckedContinuation { continuation in
            let localization = LocalizationManager.shared
            let card = GuestCheckOwnerCard { [weak self] in self?.finish($0) }
            // A new window does not inherit what the app root sets.
            .environment(\.locale, localization.locale)
            .environment(\.layoutDirection, localization.layoutDirection)
            let host = UIHostingController(rootView: card)
            host.view.backgroundColor = .clear
            let window = UIWindow(windowScene: scene)
            window.windowLevel = .alert
            window.overrideUserInterfaceStyle = .dark
            window.rootViewController = host
            // Key, so a keyboard or Switch Control reaches the card and not the screen under it.
            window.makeKeyAndVisible()
            self.window = window
            self.continuation = continuation
            // On iPad the person can close the app window that shows the card.
            sceneObserver = NotificationCenter.default.addObserver(
                forName: UIScene.didDisconnectNotification, object: scene, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.finish(.unanswered) }
            }
            UIAccessibility.post(notification: .screenChanged, argument: host.view)
        }
    }

    /// Only the first call counts.
    private func finish(_ answer: GuestCheckAnswer) {
        guard let continuation else { return }
        self.continuation = nil
        if let sceneObserver { NotificationCenter.default.removeObserver(sceneObserver) }
        sceneObserver = nil
        window?.isHidden = true
        window = nil
        continuation.resume(returning: answer)
    }
}

/// Same words as the web sign-up form (`auth.form.checkOwner`), with "device"
/// where the web says "browser". Both answers look alike: neither is a safe guess.
///
/// Not a system alert: an alert aligns its text by the phone's language, so Hebrew
/// chosen inside the app would sit on the wrong side.
struct GuestCheckOwnerCard: View {
    static let question = "Is the resume check on this device yours?"
    static let note = "If it is, we add that resume and job post to this account."
    static let yes = "Yes, add it to my account"
    static let no = "No, it's someone else's"

    let onAnswer: @MainActor (GuestCheckAnswer) -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()
            ViewThatFits(in: .vertical) {
                card
                ScrollView { card }
            }
            .padding(AppSpacing.xl)
        }
        .accessibilityAddTraits(.isModal)
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            Text(LocalizedStringKey(Self.question))
                .font(.headline)
                .foregroundStyle(AppColors.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text(LocalizedStringKey(Self.note))
                .font(.subheadline)
                .foregroundStyle(AppColors.textSecondary)
            answerButton(Self.yes, .mine)
                .padding(.top, AppSpacing.sm)
            answerButton(Self.no, .notMine)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: 360, alignment: .leading)
        .padding(AppSpacing.xl)
        .background(Theme.bgPrimary, in: RoundedRectangle(cornerRadius: AppRadii.lg))
        .glassCard(cornerRadius: AppRadii.lg)
    }

    private func answerButton(_ title: String, _ answer: GuestCheckAnswer) -> some View {
        Button { onAnswer(answer) } label: {
            Text(LocalizedStringKey(title))
                .font(.body.weight(.semibold))
                .foregroundStyle(AppColors.textPrimary)
                .multilineTextAlignment(.center)
                .padding(.vertical, AppSpacing.sm)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: AppRadii.md))
        }
        .buttonStyle(.plain)
    }
}
