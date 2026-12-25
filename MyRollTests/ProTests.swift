import StoreKit
import StoreKitTest
import XCTest
@testable import MyRoll

@MainActor
final class ProGateTests: XCTestCase {
    private func makeStore() throws -> ProStore {
        ProStore(defaults: try XCTUnwrap(UserDefaults(suiteName: "pro-tests-\(UUID().uuidString)")))
    }

    func testALockedFeatureShowsProInsteadOfRunning() throws {
        let store = try makeStore()
        var ran = false
        store.run(.editor) { ran = true }
        XCTAssertFalse(ran)
        XCTAssertEqual(store.screen, .lock(.editor))

        store.close()
        store.setTestPro(true)
        store.run(.editor) { ran = true }
        XCTAssertTrue(ran)
        XCTAssertNil(store.screen)
    }

    func testOnlyTheFrontScreenShowsPro() throws {
        let store = try makeStore()
        let tabs = UUID(), viewer = UUID()
        store.addPresenter(tabs)
        store.addPresenter(viewer)
        XCTAssertEqual(store.presenters.last, viewer)
        store.removePresenter(viewer)
        XCTAssertEqual(store.presenters, [tabs])
    }
}

/// Buys from Apple's test store on the simulator. No real money and no Apple Account.
@MainActor
final class ProPurchaseTests: XCTestCase {
    func testBuyingUnlocksAndARefundLocksAgain() async throws {
        let session = try SKTestSession(configurationFileNamed: "MyRollPro")
        session.resetToDefaultState()
        session.clearTransactions()
        session.disableDialogs = true

        let store = ProStore(defaults: try XCTUnwrap(UserDefaults(suiteName: "pro-tests-\(UUID().uuidString)")))
        // The simulator's store can need a moment to start.
        for _ in 0..<20 where store.product == nil {
            await store.refresh()
            if store.product == nil { try await Task.sleep(nanoseconds: 500_000_000) }
        }
        if store.product == nil {
            do {
                print("MYROLL-STORE: \(try await Product.products(for: [ProStore.productID]).count) products")
            } catch {
                print("MYROLL-STORE: \(error)")
            }
            throw XCTSkip("Apple's test store on this simulator returned no product, so buying was not tested")
        }
        XCTAssertEqual(store.product?.id, ProStore.productID)
        XCTAssertFalse(store.isPro)

        await store.buy()
        XCTAssertTrue(store.ownsPro, store.message ?? "")
        XCTAssertEqual(store.screen, .unlocked)

        let purchase = try XCTUnwrap(session.allTransactions().first)
        try session.refundTransaction(identifier: UInt(purchase.identifier))
        // Apple tells the app about a refund a moment later.
        for _ in 0..<20 where store.ownsPro {
            try await Task.sleep(nanoseconds: 250_000_000)
            await store.refresh()
        }
        XCTAssertFalse(store.isPro)
    }
}
