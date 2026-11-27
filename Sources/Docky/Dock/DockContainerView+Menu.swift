import AppKit
import DockyCore

extension DockContainerView {
    override func menu(for event: NSEvent) -> NSMenu? {
        let position = position(of: event)
        let model = state.model
        let entry = state.entry(at: position)
        let index = state.insertionIndex(at: position)
        let menu = NSMenu()

        if let entry, let app = entry.app {
            addAppItems(to: menu, entry: entry, bundleID: app.bundleID, path: app.path)
            menu.addItem(.separator())
        } else if let entry, entry.id == .runningFolder {
            addRunningAppItems(to: menu)
            menu.addItem(.separator())
        } else if case let .item(item) = entry?.content {
            addFolderItems(to: menu, item: item)
            let key: String.LocalizationValue = item.kind == .separator
                ? "menu.removeSeparator" : "menu.remove"
            menu.addItem(ActionMenuItem(key) { model.document.removeItem(item.id) })
            menu.addItem(.separator())
        }

        menu.addItem(ActionMenuItem("menu.addApp") { AppActions.chooseApps(for: model, at: index) })
        menu.addItem(ActionMenuItem("menu.addFolder") { AppActions.chooseFolders(for: model, at: index) })
        menu.addItem(ActionMenuItem("menu.newAppFolder") {
            let name = AppActions.newFolderName
            model.document.insert([DockItem(kind: .appFolder(name: name, apps: []))], at: index)
        })
        menu.addItem(ActionMenuItem("menu.addSeparator") {
            model.document.insert([DockItem(kind: .separator)], at: index)
        })
        menu.addItem(systemItemsMenu(at: index))
        menu.addItem(ActionMenuItem("menu.widgets") { [weak self] in self?.onGallery?(index) })
        menu.addItem(.separator())
        menu.addItem(ActionMenuItem("menu.dockSettings") { [weak self] in self?.onSettings?() })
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
        if bundleID == AppActions.finderBundleID {
            menu.addItem(.separator())
            menu.addItem(ActionMenuItem("menu.showAllWindows") {
                SystemActions.showAllWindows(bundleID: bundleID)
            })
            menu.addItem(ActionMenuItem("menu.hide") { SystemActions.hide(bundleID: bundleID) })
            menu.addItem(.separator())
        } else if bundleID == SystemActions.safariBundleID {
            menu.addItem(.separator())
            menu.addItem(ActionMenuItem("menu.safari.newWindow") {
                SystemActions.openSafariWindow(isPrivate: false)
            })
            menu.addItem(ActionMenuItem("menu.safari.newPrivateWindow") {
                SystemActions.openSafariWindow(isPrivate: true)
            })
            menu.addItem(.separator())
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

    private func addFolderItems(to menu: NSMenu, item: DockItem) {
        let model = state.model
        switch item.kind {
        case let .appFolder(name, _):
            menu.addItem(ActionMenuItem("menu.open") { [weak self] in
                self?.onFolder?(item.id, true)
            })
            menu.addItem(ActionMenuItem("menu.renameFolder") {
                AppActions.renameFolder(item.id, name: name, model: model)
            })
            menu.addItem(ActionMenuItem("menu.addAppToFolder") {
                AppActions.chooseApps(forFolder: item.id, model: model)
            })
            menu.addItem(ActionMenuItem("menu.dissolveFolder") {
                model.document.dissolveFolder(item.id)
            })
        case let .folder(path):
            menu.addItem(ActionMenuItem("menu.open") { [weak self] in
                self?.onFolder?(item.id, true)
            })
            menu.addItem(ActionMenuItem("menu.showInFinder") {
                NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: path)])
            })
        case let .system(system):
            menu.addItem(ActionMenuItem("menu.open") { [weak self] in
                self?.onFolder?(item.id, true)
            })
            let folder: URL? = switch system {
            case .downloads: SystemActions.downloadsURL
            case .applications: SystemActions.applicationsURL
            case .trash: SystemActions.trash.directory
            case .clipboard, .launcher: nil
            }
            if let folder {
                menu.addItem(ActionMenuItem("menu.showInFinder") { NSWorkspace.shared.open(folder) })
            }
            if system == .trash {
                menu.addItem(ActionMenuItem("menu.emptyTrash") { [weak self] in
                    SystemActions.confirmEmptyTrash()
                    self?.state.refreshTiles()
                })
            }
        case let .widget(widget):
            if widget.kind == .pomodoro { addPomodoroItems(to: menu) }
            if widget.kind == .music {
                let model = state.model
                menu.addItem(ActionMenuItem("menu.player") { model.showPlayer() })
            }
            menu.addItem(ActionMenuItem("menu.editWidget") { [weak self] in
                self?.onEditWidget?(item.id)
            })
        case let .file(path):
            menu.addItem(ActionMenuItem("menu.open") { NSWorkspace.shared.open(URL(filePath: path)) })
            menu.addItem(ActionMenuItem("menu.showInFinder") {
                NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: path)])
            })
        case .app, .separator:
            break
        }
    }

    private func addPomodoroItems(to menu: NSMenu) {
        let pomodoro = state.widgets.pomodoro
        let titles: [(PomodoroCommand, String.LocalizationValue)] = [
            (.startPause, pomodoro.session.isRunning ? "pomodoro.pause" : "pomodoro.start"),
            (.skip, "pomodoro.skip"), (.restart, "pomodoro.restart"), (.stop, "pomodoro.stop"),
            (.reset, "pomodoro.reset"),
        ]
        for (command, key) in titles {
            menu.addItem(ActionMenuItem(key) { pomodoro.perform(command) })
        }
        menu.addItem(.separator())
    }

    /// Untermenü zum Anheften der Systemelemente; Vorhandene sind ausgegraut.
    private func systemItemsMenu(at index: Int) -> NSMenuItem {
        let model = state.model
        let submenu = NSMenu()
        let finderPath = "/System/Library/CoreServices/Finder.app"
        let hasFinder = model.document.items.contains {
            if case let .app(bundleID, _) = $0.kind { bundleID == AppActions.finderBundleID } else { false }
        }
        let finder = ActionMenuItem(title: AppActions.name(path: finderPath)) {
            let item = DockItem(kind: .app(bundleID: AppActions.finderBundleID, path: finderPath))
            model.document.insert([item], at: index)
        }
        if hasFinder { finder.action = nil }
        submenu.addItem(finder)
        let systems: [(SystemItemKind, String.LocalizationValue)] = [
            (.downloads, "dock.item.downloads"), (.applications, "dock.item.applications"),
            (.clipboard, "dock.item.clipboard"), (.launcher, "dock.item.launcher"), (.trash, "dock.item.trash"),
        ]
        for (system, key) in systems {
            let item = ActionMenuItem(key) {
                model.document.insert([DockItem(kind: .system(system))], at: index)
            }
            if model.document.items.contains(where: { $0.kind == .system(system) }) { item.action = nil }
            submenu.addItem(item)
        }
        let item = NSMenuItem(
            title: String(localized: "menu.addSystemItem", bundle: .docky), action: nil, keyEquivalent: ""
        )
        item.submenu = submenu
        return item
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
