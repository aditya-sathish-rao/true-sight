import Foundation
import TrueSightUI

extension AppModel {
    // MARK: - Panel and deep links

    func detach(filter: WorkspaceFilter) {
        panelController.show(filter: filter)
        surfaceOpened()
    }

    func togglePanel() {
        panelController.toggle(filter: .all)
        surfaceOpened()
    }

    /// `truesight://panel` or `truesight://panel?workspace=<uuid>` opens the panel, optionally filtered.
    func open(_ url: URL) {
        guard url.scheme?.lowercased() == "truesight" else { return }
        var filter = WorkspaceFilter.all
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let raw = components?.queryItems?.first(where: { $0.name == "workspace" })?.value
        if let raw, let id = UUID(uuidString: raw) {
            filter = .workspace(id)
        }
        detach(filter: filter)
    }

    var panelController: PanelController {
        if let panelControllerInstance {
            return panelControllerInstance
        }
        let controller = PanelController(model: self)
        panelControllerInstance = controller
        return controller
    }
}
