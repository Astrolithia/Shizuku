import Foundation
import SwiftUI
import UIKit

// MARK: - Double-Tap Detection State Machine

struct DiscoverTabTapTracker: Sendable {
    static let defaultDoubleTapWindow: TimeInterval = 0.45
    static let defaultDeduplicationWindow: TimeInterval = 0.03

    let doubleTapWindow: TimeInterval
    let deduplicationWindow: TimeInterval
    private(set) var lastTapTimestamp: TimeInterval?

    init(
        doubleTapWindow: TimeInterval = Self.defaultDoubleTapWindow,
        deduplicationWindow: TimeInterval = Self.defaultDeduplicationWindow
    ) {
        self.doubleTapWindow = doubleTapWindow
        self.deduplicationWindow = deduplicationWindow
    }

    /// Records a tap on the Discover tab.
    /// - Ignores duplicate signals from the same physical touch arriving within `deduplicationWindow`.
    /// - Returns `true` when a second distinct tap arrives within `doubleTapWindow`, then resets
    ///   so a rapid third tap does not double-fire.
    mutating func recordDiscoverTap(at timestamp: TimeInterval) -> Bool {
        if let previous = lastTapTimestamp {
            let delta = timestamp - previous
            if delta >= 0 && delta <= deduplicationWindow {
                return false
            }
            if delta > deduplicationWindow && delta <= doubleTapWindow {
                lastTapTimestamp = nil
                return true
            }
        }
        lastTapTimestamp = timestamp
        return false
    }

    mutating func reset() {
        lastTapTimestamp = nil
    }
}

// MARK: - Passive UITabBar Re-Tap Observer (Preserves SwiftUI TabView Delegate)

/// Observes physical taps on the Discover tab item without replacing `UITabBarController.delegate`,
/// ensuring re-taps on the already-selected Discover tab are reliably delivered on iOS 26.
struct DiscoverTabBarTapObserver: UIViewControllerRepresentable {
    let discoverTitle: String
    let isDiscoverSelected: Bool
    let onDiscoverTabTapped: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            discoverTitle: discoverTitle,
            isDiscoverSelected: isDiscoverSelected,
            onDiscoverTabTapped: onDiscoverTabTapped
        )
    }

    func makeUIViewController(context: Context) -> ObserverViewController {
        let controller = ObserverViewController()
        controller.coordinator = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: ObserverViewController, context: Context) {
        context.coordinator.discoverTitle = discoverTitle
        context.coordinator.isDiscoverSelected = isDiscoverSelected
        context.coordinator.onDiscoverTabTapped = onDiscoverTabTapped
        uiViewController.attachIfNeeded()
    }

    @MainActor
    final class ObserverViewController: UIViewController {
        weak var coordinator: Coordinator?

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            attachIfNeeded()
        }

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            attachIfNeeded()
        }

        func attachIfNeeded() {
            guard let tabBarController = findTabBarController(),
                  let coordinator else { return }
            coordinator.attach(to: tabBarController)
        }

        private func findTabBarController() -> UITabBarController? {
            if let direct = tabBarController {
                return direct
            }
            var current: UIViewController? = parent
            while let controller = current {
                if let tbc = controller as? UITabBarController {
                    return tbc
                }
                if let tbc = controller.tabBarController {
                    return tbc
                }
                current = controller.parent
            }
            return nil
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var discoverTitle: String
        var isDiscoverSelected: Bool
        var onDiscoverTabTapped: () -> Void

        private weak var attachedContainerView: UIView?
        private weak var attachedTabBar: UITabBar?
        private weak var attachedTabBarController: UITabBarController?
        private var tapRecognizer: UITapGestureRecognizer?

        init(
            discoverTitle: String,
            isDiscoverSelected: Bool,
            onDiscoverTabTapped: @escaping () -> Void
        ) {
            self.discoverTitle = discoverTitle
            self.isDiscoverSelected = isDiscoverSelected
            self.onDiscoverTabTapped = onDiscoverTabTapped
        }

        func attach(to tabBarController: UITabBarController) {
            let tabBar = tabBarController.tabBar
            let container = tabBarController.view ?? tabBar
            attachedTabBarController = tabBarController
            attachedTabBar = tabBar
            guard attachedContainerView !== container else { return }

            if let oldContainer = attachedContainerView, let oldRecognizer = tapRecognizer {
                oldContainer.removeGestureRecognizer(oldRecognizer)
            }

            let recognizer = UITapGestureRecognizer(target: self, action: #selector(handleContainerTap(_:)))
            recognizer.cancelsTouchesInView = false
            recognizer.delaysTouchesBegan = false
            recognizer.delaysTouchesEnded = false
            recognizer.delegate = self
            container.addGestureRecognizer(recognizer)

            attachedContainerView = container
            tapRecognizer = recognizer
        }

        @objc private func handleContainerTap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended,
                  let container = attachedContainerView else { return }
            let location = recognizer.location(in: container)
            guard isTapOnDiscoverTab(at: location, in: container) else { return }
            onDiscoverTabTapped()
        }

        private func isTapOnDiscoverTab(at location: CGPoint, in container: UIView) -> Bool {
            // Only consider taps inside the bottom tab bar region (handles expanded & iOS 26 minimized floating bar).
            let bottomZoneTop = container.bounds.height - 140
            guard location.y >= bottomZoneTop else { return false }

            let hitView = container.hitTest(location, with: nil)

            // 1. Inspect hit view hierarchy for explicit Discover tab button / label inside tab bar chrome.
            var insideTabBarChrome = false
            var matchedDiscoverLabel = false
            var candidate = hitView
            while let view = candidate, view !== container {
                let className = NSStringFromClass(type(of: view))
                if view === attachedTabBar
                    || view is UITabBar
                    || className.contains("TabBar")
                    || className.contains("TabButton")
                    || className.contains("TabPlatter") {
                    insideTabBarChrome = true
                }
                if view.accessibilityLabel == discoverTitle || view.accessibilityIdentifier == discoverTitle {
                    matchedDiscoverLabel = true
                }
                if let label = view as? UILabel, label.text == discoverTitle {
                    matchedDiscoverLabel = true
                }
                candidate = view.superview
            }

            if matchedDiscoverLabel && insideTabBarChrome {
                return true
            }

            // 2. Fallback: verify touch landed inside the tab bar's leading (Discover) slot.
            guard let tabBar = attachedTabBar, !tabBar.isHidden else { return false }
            let pointInTabBar = container.convert(location, to: tabBar)
            guard tabBar.bounds.contains(pointInTabBar) || insideTabBarChrome else { return false }
            guard isDiscoverSelected || attachedTabBarController?.selectedIndex == 0 else {
                return false
            }

            let width = tabBar.bounds.width
            guard width > 0 else { return false }
            let isRTL = tabBar.effectiveUserInterfaceLayoutDirection == .rightToLeft
            let itemCount = max(tabBar.items?.count ?? 4, 4)
            let slotWidth = width / CGFloat(itemCount)
            if isRTL {
                return pointInTabBar.x >= (width - slotWidth)
            }
            return pointInTabBar.x <= slotWidth
        }

        nonisolated func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }
    }
}
