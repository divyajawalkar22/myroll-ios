import SwiftUI
import UIKit

/// What iOS opens when someone picks MyRoll in another app's share sheet.
final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .dark
        // A swipe down could stop a copy halfway. The screen has its own Cancel and Done.
        isModalInPresentation = true

        let items = extensionContext?.inputItems.compactMap { $0 as? NSExtensionItem } ?? []
        let model = ShareModel(providers: items.flatMap { $0.attachments ?? [] })
        let host = UIHostingController(rootView: ShareView(
            model: model,
            onCancel: { [weak self] in self?.extensionContext?.cancelRequest(withError: CocoaError(.userCancelled)) },
            onDone: { [weak self] in self?.extensionContext?.completeRequest(returningItems: nil) }
        ))
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
    }
}
