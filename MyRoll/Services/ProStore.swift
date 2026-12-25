import Foundation
import Observation
import StoreKit

/// MyRoll Pro: one purchase, kept by Apple. There is no MyRoll server, so Restore works after reinstalling
/// or on a new iPhone with the same Apple Account. Android equivalent: `MyRollBilling`.
@MainActor
@Observable
final class ProStore {
    enum Screen: Equatable {
        /// Someone tapped this feature without Pro.
        case lock(ProFeature)
        /// The whole Pro page.
        case page
        /// Right after buying.
        case unlocked
    }

    nonisolated static let productID = "myroll_lifetime"

    /// Test builds have a Pro switch in Settings, because the App Store only sells to the store app.
    nonisolated static var hasTestSwitch: Bool {
        #if PRO_TEST_SWITCH
        return true
        #else
        return false
        #endif
    }

    private enum Keys {
        static let ownsPro = "ownsPro"
        static let testPro = "testPro"
    }

    private(set) var product: Product?
    private(set) var ownsPro: Bool
    private(set) var isTestPro: Bool
    private(set) var isBusy = false
    private(set) var message: String?
    private(set) var screen: Screen?
    /// Where Pro screens can show. The last one is in front.
    private(set) var presenters: [UUID] = []

    private let defaults: UserDefaults
    @ObservationIgnored private var updates: Task<Void, Never>?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // Remembered, so Pro is there at once on the next launch, before Apple has answered.
        ownsPro = defaults.bool(forKey: Keys.ownsPro)
        isTestPro = Self.hasTestSwitch && defaults.bool(forKey: Keys.testPro)
    }

    var isPro: Bool { ownsPro || isTestPro }

    /// Test builds can't get a price from Apple, so they show a sample one to judge the layout.
    var usesSamplePrice: Bool { Self.hasTestSwitch && product == nil }
    var price: String? { product?.displayPrice ?? (usesSamplePrice ? "$6.99" : nil) }

    // MARK: Locks

    /// Does it with Pro. Without it, shows what Pro is instead.
    func run(_ feature: ProFeature, _ action: () -> Void) {
        if isPro { action() } else { open(.lock(feature)) }
    }

    func open(_ screen: Screen) {
        message = nil
        self.screen = screen
    }

    func close() {
        screen = nil
        message = nil
    }

    func addPresenter(_ id: UUID) {
        presenters.removeAll { $0 == id }
        presenters.append(id)
    }

    func removePresenter(_ id: UUID) { presenters.removeAll { $0 == id } }

    // MARK: Apple

    /// Listens for purchases finished elsewhere: approved by a parent, or made on another device.
    func start() {
        guard updates == nil else { return }
        updates = Task { [weak self] in
            for await update in Transaction.updates {
                if case .verified(let transaction) = update { await transaction.finish() }
                await self?.checkPurchase()
            }
        }
    }

    /// Asks again whenever MyRoll comes back to the screen, so a changed price shows before anyone buys.
    func refresh() async {
        start()
        await checkPurchase()
        if let found = try? await Product.products(for: [Self.productID]).first { product = found }
    }

    /// A refunded purchase no longer counts.
    private func checkPurchase() async {
        var owns = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result, transaction.productID == Self.productID, transaction.revocationDate == nil { owns = true }
        }
        guard owns != ownsPro else { return }
        ownsPro = owns
        defaults.set(owns, forKey: Keys.ownsPro)
        if owns, message == Self.waiting { message = nil }
    }

    private static let waiting = "Waiting for approval. Pro unlocks as soon as it’s approved."

    func buy() async {
        guard !isBusy else { return }
        message = nil
        isBusy = true
        defer { isBusy = false }
        if product == nil { await refresh() }
        guard let product else {
            if usesSamplePrice {
                setTestPro(true)
                screen = .unlocked
            } else {
                message = "Couldn’t load the price from the App Store. Try again."
            }
            return
        }
        do {
            switch try await product.purchase() {
            case .success(.verified(let transaction)):
                await transaction.finish()
                await checkPurchase()
                if ownsPro { screen = .unlocked }
            case .success(.unverified): message = "Apple couldn’t confirm this purchase. Try Restore."
            case .pending: message = Self.waiting
            case .userCancelled: break
            @unknown default: break
            }
        } catch {
            message = "The App Store couldn’t finish. Try again."
        }
    }

    /// Apple may ask the user to sign in.
    func restore() async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        message = "Checking the App Store…"
        do {
            try await AppStore.sync()
            await checkPurchase()
            message = ownsPro ? "MyRoll Pro is back." : "No MyRoll Pro purchase on this Apple Account."
        } catch StoreKitError.userCancelled {
            message = nil
        } catch {
            message = "Couldn’t reach the App Store. Try again."
        }
    }

    /// Test builds only: turns Pro on or off without Apple.
    func setTestPro(_ isOn: Bool) {
        guard Self.hasTestSwitch else { return }
        isTestPro = isOn
        defaults.set(isOn, forKey: Keys.testPro)
    }
}
