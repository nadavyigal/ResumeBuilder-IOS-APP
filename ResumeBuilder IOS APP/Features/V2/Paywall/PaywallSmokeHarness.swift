#if DEBUG
import SwiftUI

/// Shows the export paywall sheet with sample prices and no StoreKit, so its
/// layout and copy can be checked in a simulator, including Hebrew RTL.
/// The prices are samples for the screenshot; the real sheet shows
/// `product.displayPrice` from the App Store.
///
/// DEBUG only, reached via `--smoke-paywall` (add `--smoke-he` for Hebrew),
/// the same convention as `--smoke-diagnosis`. `--smoke-paywall-sub` shows the
/// sheet for an account whose Pro plan hit its fair-use cap. It ships in no
/// Release build.
struct PaywallSmokeHarness: View {
    @State private var appState = AppState()
    @State private var optimizationId: String? = "smoke-optimization"

    private var wantsHebrew: Bool {
        ProcessInfo.processInfo.arguments.contains("--smoke-he")
    }

    private var wantsActivePlan: Bool {
        ProcessInfo.processInfo.arguments.contains("--smoke-paywall-sub")
    }

    var body: some View {
        Color.black
            .ignoresSafeArea()
            .sheet(item: Binding(
                get: { optimizationId.map(SmokeItem.init) },
                set: { optimizationId = $0?.id }
            )) { item in
                ExportPaywallSheet(
                    optimizationId: item.id,
                    model: ExportPaywallModel(optimizationId: item.id, fixtureOffers: Self.sampleOffers),
                    onUnlocked: {},
                    onClose: { optimizationId = nil }
                )
            }
            .environment(appState)
            .onAppear {
                if wantsHebrew { LocalizationManager.shared.setLanguage(.hebrew) }
                if wantsActivePlan {
                    appState.subscription = SubscriptionStatus(active: true, productId: "resumely.pro.monthly", periodExports: 40, periodCap: 40)
                }
            }
    }

    /// Sample USD prices for the screenshot only. The live sheet formats
    /// StoreKit `product.price` with `product.priceFormatStyle`.
    private static var sampleOffers: [PackOffer] {
        let usd = Decimal.FormatStyle.Currency(code: "USD", locale: Locale(identifier: "en_US"))
        return [
            PackOffer(
                id: "resumely.exports.14",
                credits: 14,
                displayPrice: "$7.99",
                perDownloadPrice: PackOffer.formattedPerDownload(price: Decimal(string: "7.99")!, credits: 14, formatStyle: usd)
            ),
            PackOffer(
                id: "resumely.exports.5.v2",
                credits: 5,
                displayPrice: "$3.99",
                perDownloadPrice: PackOffer.formattedPerDownload(price: Decimal(string: "3.99")!, credits: 5, formatStyle: usd)
            ),
            PackOffer(id: "resumely.pro.monthly", credits: 0, displayPrice: "$9.99", isSubscription: true),
        ]
    }

    private struct SmokeItem: Identifiable {
        let id: String
    }
}
#endif
