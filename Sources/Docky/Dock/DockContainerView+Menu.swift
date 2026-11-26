import AppKit
import DockyCore

extension DockContainerView {
    override func menu(for event: NSEvent) -> NSMenu? {
        let x = x(of: event)
        let model = state.model
        let entry = state.entry(at: x)
        let index = state.insertionIndex(at: x)
        let menu = NSMenu()

        if let entry, let app = entry.app {
            addAppItems(to: menu, entry: entry, bundleID: app.bundleID, path: app.path)
            menu.addItem(.separator())
        } else if let entry, entry.id == .runningFolder {
            addRunningAppItems(to: menu)
            menu.addItem(.separator())
        } else if case let .item(item) = entry?.content {
            let key: String.LocalizationValue = item.kind == .separator
                ? "menu.removeSeparator" : "menu.remove"
            menu.addItem(ActionMenuItem(key) { model.document.removeItem(item.id) })
            menu.addItem(.separator())
        }

        menu.addItem(ActionMenuItem("menu.addApp") { AppActions.chooseApps(for: model, at: index) })
        menu.addItem(ActionMenuItem("menu.addSeparator") {
            model.document.insert([DockItem(kind: .separator)], at: index)
        })
        return menu
    }

    private func addAppItems(to menu: NSMenu, entry: DockEntry, bundleID: String, path: String) {
        let model = state.model
        menu.addItem(ActionMenuItem("menu.open") {
            AppActions.open(bundleID: bundleID, path: path)
        })
        menu.addItem(ActionMenuItem("menu.showInFinder") {
            AppActions.showInFinder(bundleID: bundleID, path: path)
        })
        if case let .item(item) = entry.content {
            menu.addItem(ActionMenuItem("menu.chooseIcon") {
                AppActions.chooseIcon(for: item.id, model: model)
            })
            if item.customIcon != nil {
                menu.addItem(ActionMenuItem("menu.resetIcon") {
                    guard let index = model.document.items.firstIndex(where: { $0.id == item.id })
                    else { return }
                    model.document.items[index].customIcon = nil
                })
            }
        }
        // Den Finder startet macOS sofort neu, Beenden wäre sinnlos.
        if bundleID != AppActions.finderBundleID,
           !RunningAppsMonitor.instances(bundleID: bundleID, path: path).isEmpty {
            menu.addItem(ActionMenuItem("menu.quitApp") {
                AppActions.quit(bundleID: bundleID, path: path)
            })
        }
        switch entry.content {
        case let .item(item):
            menu.addItem(ActionMenuItem("menu.remove") { model.document.removeItem(item.id) })
        case .running:
            menu.addItem(ActionMenuItem("menu.keepInDock") {
                let item = DockItem(kind: .app(bundleID: bundleID, path: path))
                model.document.addApps([item], at: model.document.items.count)
            })
        case .runningSeparator, .runningFolder:
            break
        }
    }

    /// Inhalt des Ordners „Aktive Apps“.
    func addRunningAppItems(to menu: NSMenu) {
        let apps = runningApps()
        for app in apps {
            let title = AppActions.name(path: app.path)
            let item = ActionMenuItem(title: title) {
                AppActions.open(bundleID: app.bundleID, path: app.path)
            }
            let icon = NSWorkspace.shared.icon(forFile: app.path)
            icon.size = NSSize(width: 18, height: 18)
            item.image = icon
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let quittable = apps.filter { $0.bundleID != AppActions.finderBundleID }
        let quitAll = ActionMenuItem("menu.quitAll") {
            for app in quittable {
                AppActions.quit(bundleID: app.bundleID, path: app.path)
            }
        }
        // Ohne Aktion graut macOS den Eintrag aus.
        if quittable.isEmpty { quitAll.action = nil }
        menu.addItem(quitAll)
    }
}
