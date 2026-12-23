import Foundation
import UIKit
import UniformTypeIdentifiers
import Display
import SwiftSignalKit
import TelegramPresentationData
import ItemListUI
import AccountContext
import MellowsgramPlugins

private func pluginText(_ english: String, _ russian: String, languageCode: String) -> String {
    return languageCode.lowercased().hasPrefix("ru") ? russian : english
}

public func mellowsgramOfferPluginInstall(data: Data, presenting: UIViewController, languageCode: String) {
    let package: MellowsgramPluginPackage
    do {
        package = try MellowsgramPluginPackage(data: data)
    } catch {
        let alert = UIAlertController(title: pluginText("Invalid plugin", "Некорректный плагин", languageCode: languageCode), message: error.localizedDescription, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        presenting.present(alert, animated: true)
        return
    }
    let permissions = package.manifest.permissions.map { "• \($0.warning)" }.joined(separator: "\n")
    let warning = pluginText(
        "Install only plugins from authors you trust. A malicious plugin can read messages, send requests as your account, and steal account data.\n\nPermissions:\n",
        "Устанавливайте плагины только от авторов, которым доверяете. Вредоносный плагин может читать сообщения, отправлять запросы от вашего имени и украсть данные аккаунта.\n\nРазрешения:\n",
        languageCode: languageCode
    )
    let alert = UIAlertController(title: "\(package.manifest.name) \(package.manifest.version)", message: warning + (permissions.isEmpty ? "—" : permissions), preferredStyle: .alert)
    alert.addAction(UIAlertAction(title: pluginText("Cancel", "Отмена", languageCode: languageCode), style: .cancel))
    alert.addAction(UIAlertAction(title: pluginText("Install", "Установить", languageCode: languageCode), style: .destructive, handler: { _ in
        do {
            try MellowsgramPluginManager.shared.install(package)
            MellowsgramPluginManager.shared.setEnabled(true, id: package.manifest.id)
        } catch {
            let failure = UIAlertController(title: pluginText("Installation failed", "Ошибка установки", languageCode: languageCode), message: error.localizedDescription, preferredStyle: .alert)
            failure.addAction(UIAlertAction(title: "OK", style: .default))
            presenting.present(failure, animated: true)
        }
    }))
    presenting.present(alert, animated: true)
}

private final class MellowsgramPluginPickerDelegate: NSObject, UIDocumentPickerDelegate {
    let selected: (URL) -> Void

    init(selected: @escaping (URL) -> Void) {
        self.selected = selected
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        if let url = urls.first {
            let selected = self.selected
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { selected(url) }
        }
    }
}

private final class MellowsgramPluginControllerArguments {
    let importFile: () -> Void
    let openPlugin: (String) -> Void
    let pickerDelegate: MellowsgramPluginPickerDelegate

    init(importFile: @escaping () -> Void, openPlugin: @escaping (String) -> Void, pickerDelegate: MellowsgramPluginPickerDelegate) {
        self.importFile = importFile
        self.openPlugin = openPlugin
        self.pickerDelegate = pickerDelegate
    }
}

private final class MellowsgramPluginSettingArguments {
    let update: (String, Bool) -> Void

    init(update: @escaping (String, Bool) -> Void) {
        self.update = update
    }
}

private enum MellowsgramPluginSettingEntry: ItemListNodeEntry {
    case toggle(index: Int32, key: String, title: String, value: Bool)

    var section: ItemListSectionId { return 0 }
    var stableId: Int32 {
        switch self {
        case let .toggle(index, _, _, _): return index
        }
    }

    static func < (lhs: MellowsgramPluginSettingEntry, rhs: MellowsgramPluginSettingEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! MellowsgramPluginSettingArguments
        switch self {
        case let .toggle(_, key, title, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: value, sectionId: self.section, style: .blocks, updated: { arguments.update(key, $0) })
        }
    }
}

private func mellowsgramPluginSettingsController(context: AccountContext, pluginId: String) -> ViewController {
    let arguments = MellowsgramPluginSettingArguments(update: { key, value in
        MellowsgramPluginManager.shared.setSetting(pluginId: pluginId, key: key, value: value)
    })
    let signal = combineLatest(context.sharedContext.presentationData, MellowsgramPluginManager.shared.snapshots)
    |> deliverOnMainQueue
    |> map { presentationData, plugins -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let plugin = plugins.first(where: { $0.manifest.id == pluginId })
        let entries: [MellowsgramPluginSettingEntry] = (plugin?.manifest.settings ?? []).enumerated().compactMap { index, setting in
            guard let value = MellowsgramPluginManager.shared.settingValue(pluginId: pluginId, key: setting.id) else { return nil }
            return .toggle(index: Int32(index), key: setting.id, title: setting.title, value: value)
        }
        let state = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(plugin?.manifest.name ?? "Plugin"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let list = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: true)
        return (state, (list, arguments))
    }
    return ItemListController(context: context, state: signal)
}

private enum MellowsgramPluginEntry: ItemListNodeEntry {
    case importFile
    case warning
    case plugin(index: Int32, id: String, name: String, detail: String)

    var section: ItemListSectionId {
        switch self {
        case .importFile, .warning: return 0
        case .plugin: return 1
        }
    }

    var stableId: Int32 {
        switch self {
        case .importFile: return 0
        case .warning: return 1
        case let .plugin(index, _, _, _): return 100 + index
        }
    }

    static func < (lhs: MellowsgramPluginEntry, rhs: MellowsgramPluginEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! MellowsgramPluginControllerArguments
        let languageCode = presentationData.strings.primaryComponent.languageCode
        switch self {
        case .importFile:
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: pluginText("Import .plugin file", "Импортировать .plugin файл", languageCode: languageCode), label: "", sectionId: self.section, style: .blocks, disclosureStyle: .arrow, action: arguments.importFile)
        case .warning:
            return ItemListTextItem(presentationData: presentationData, text: .plain(pluginText("Plugins can access your account. Install only files you trust.", "Плагины могут получить доступ к аккаунту. Устанавливайте только проверенные файлы.", languageCode: languageCode)), sectionId: self.section)
        case let .plugin(_, id, name, detail):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: name, label: detail, sectionId: self.section, style: .blocks, disclosureStyle: .arrow, action: { arguments.openPlugin(id) })
        }
    }
}

public func mellowsgramPluginsController(context: AccountContext) -> ViewController {
    weak var weakController: ItemListController?
    let pickerDelegate = MellowsgramPluginPickerDelegate(selected: { url in
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let controller = weakController else { return }
        let languageCode = context.sharedContext.currentPresentationData.with { $0 }.strings.primaryComponent.languageCode
        let package: MellowsgramPluginPackage
        do {
            package = try MellowsgramPluginPackage(url: url)
        } catch {
            let alert = UIAlertController(title: pluginText("Invalid plugin", "Некорректный плагин", languageCode: languageCode), message: error.localizedDescription, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            controller.present(alert, animated: true)
            return
        }
        mellowsgramOfferPluginInstall(data: package.data, presenting: controller, languageCode: languageCode)
    })
    let arguments = MellowsgramPluginControllerArguments(importFile: {
        guard let controller = weakController else { return }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)
        picker.delegate = pickerDelegate
        controller.present(picker, animated: true)
    }, openPlugin: { id in
        guard let controller = weakController,
              let plugin = MellowsgramPluginManager.shared.installed().first(where: { $0.manifest.id == id }) else { return }
        let languageCode = context.sharedContext.currentPresentationData.with { $0 }.strings.primaryComponent.languageCode
        let alert = UIAlertController(title: plugin.manifest.name, message: plugin.manifest.description, preferredStyle: .alert)
        if !(plugin.manifest.settings ?? []).isEmpty {
            alert.addAction(UIAlertAction(title: pluginText("Configure", "Настроить", languageCode: languageCode), style: .default, handler: { _ in
                (controller.navigationController as? NavigationController)?.pushViewController(mellowsgramPluginSettingsController(context: context, pluginId: id))
            }))
        }
        alert.addAction(UIAlertAction(title: plugin.enabled ? pluginText("Disable", "Выключить", languageCode: languageCode) : pluginText("Enable", "Включить", languageCode: languageCode), style: .default, handler: { _ in
            MellowsgramPluginManager.shared.setEnabled(!plugin.enabled, id: id)
        }))
        alert.addAction(UIAlertAction(title: pluginText("Delete", "Удалить", languageCode: languageCode), style: .destructive, handler: { _ in
            MellowsgramPluginManager.shared.remove(id: id)
        }))
        alert.addAction(UIAlertAction(title: pluginText("Cancel", "Отмена", languageCode: languageCode), style: .cancel))
        controller.present(alert, animated: true)
    }, pickerDelegate: pickerDelegate)

    let signal = combineLatest(context.sharedContext.presentationData, MellowsgramPluginManager.shared.snapshots)
    |> deliverOnMainQueue
    |> map { presentationData, plugins -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let languageCode = presentationData.strings.primaryComponent.languageCode
        let entries: [MellowsgramPluginEntry] = [.importFile, .warning] + plugins.enumerated().map { index, plugin in
            let status = plugin.enabled ? pluginText("Enabled", "Включён", languageCode: languageCode) : pluginText("Disabled", "Выключен", languageCode: languageCode)
            return .plugin(index: Int32(index), id: plugin.manifest.id, name: plugin.manifest.name, detail: plugin.error ?? "\(plugin.manifest.version) · \(status)")
        }
        let state = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(pluginText("Plugins", "Плагины", languageCode: languageCode)), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let list = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: true)
        return (state, (list, arguments))
    }
    let controller = ItemListController(context: context, state: signal)
    weakController = controller
    return controller
}
