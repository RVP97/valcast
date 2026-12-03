import SwiftUI

/// Extension point allowing built-in and external features to contribute Notch pages and activities.
@MainActor
protocol NotchModule: Identifiable {
    var id: String { get }
    var title: String { get }
    var systemImage: String { get }
    var hasActiveBadge: Bool { get }
    var liveActivity: NotchLiveActivity? { get }
    func makePageView() -> AnyView
}

extension NotchModule {
    var hasActiveBadge: Bool { false }
    var liveActivity: NotchLiveActivity? { nil }
}

/// Drop tray storage seam so ShelfCoordinator can replace the default self-contained tray later.
@MainActor
protocol NotchDropTarget: AnyObject {
    var items: [NotchDropItem] { get }
    func accept(urls: [URL])
    func remove(id: UUID)
    func clear()
    func open(_ item: NotchDropItem)
    func revealInFinder(_ item: NotchDropItem)
}

/// Concrete adapter wrapping closures for built-in Notch pages.
@MainActor
struct BuiltInNotchModule: NotchModule {
    let id: String
    let title: String
    let systemImage: String
    private let activeBadge: @MainActor () -> Bool
    private let activityProvider: @MainActor () -> NotchLiveActivity?
    private let pageBuilder: @MainActor () -> AnyView

    init(
        id: NotchModuleID,
        title: String,
        systemImage: String,
        hasActiveBadge: @escaping @MainActor () -> Bool = { false },
        liveActivity: @escaping @MainActor () -> NotchLiveActivity? = { nil },
        @ViewBuilder page: @escaping @MainActor () -> some View
    ) {
        self.id = id.rawValue
        self.title = title
        self.systemImage = systemImage
        self.activeBadge = hasActiveBadge
        self.activityProvider = liveActivity
        self.pageBuilder = { AnyView(page()) }
    }

    var hasActiveBadge: Bool { activeBadge() }
    var liveActivity: NotchLiveActivity? { activityProvider() }
    func makePageView() -> AnyView { pageBuilder() }
}
