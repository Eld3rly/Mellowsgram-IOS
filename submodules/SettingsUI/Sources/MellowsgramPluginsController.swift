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

private func pluginPermissionText(_ permission: MellowsgramPluginPermission, languageCode: String) -> String {
    switch permission {
    case .messagesRead: return pluginText("Read messages", "Чтение сообщений", languageCode: languageCode)
    case .messagesSend: return pluginText("Send messages", "Отправка сообщений", languageCode: languageCode)
    case .menu: return pluginText("Message menu", "Меню сообщений", languageCode: languageCode)
    case .settings: return pluginText("Plugin settings", "Настройки плагина", languageCode: languageCode)
    case .storage: return pluginText("Local storage", "Локальное хранилище", languageCode: languageCode)
    case .mtprotoIntercept: return pluginText("Read and change MTProto traffic", "Чтение и изменение MTProto-трафика", languageCode: languageCode)
    case .network: return pluginText("HTTPS requests", "HTTPS-запросы", languageCode: languageCode)
    case .hooksMethods: return pluginText("Method hooks", "Хуки методов", languageCode: languageCode)
    case .nativeReflection: return pluginText("Native reflection", "Native reflection", languageCode: languageCode)
    case .nativeFullAccess: return pluginText("Full native access", "Полный native-доступ", languageCode: languageCode)
    case .uiDialogs: return pluginText("Dialogs and prompts", "Диалоги и запросы", languageCode: languageCode)
    case .uiCustom: return pluginText("Custom plugin forms", "Формы плагина", languageCode: languageCode)
    case .localMedia: return pluginText("Local media files", "Локальные медиафайлы", languageCode: languageCode)
    }
}

private func pluginPermissionsSummary(_ manifest: MellowsgramPluginManifest, languageCode: String) -> String {
    let permissions = manifest.permissions.map { "\($0.isDangerous ? "⚠️" : "•") \(pluginPermissionText($0, languageCode: languageCode))" }.joined(separator: "\n")
    let domains = (manifest.networkDomains ?? []).map { "• \($0)" }.joined(separator: "\n")
    return permissions + (domains.isEmpty ? "" : "\n\n" + pluginText("Allowed domains:", "Разрешённые домены:", languageCode: languageCode) + "\n" + domains)
}

private func pluginDangerWarning(_ manifest: MellowsgramPluginManifest, languageCode: String) -> String {
    guard manifest.permissions.contains(where: { $0.isDangerous }) else { return "" }
    return pluginText(
        "⚠️ This plugin requests dangerous permissions. Before installing it, make sure you trust its publisher. It may read account data, hook app methods, or send data to approved domains.\n\n",
        "⚠️ Плагин запрашивает опасные разрешения. Перед установкой убедитесь, что доверяете его автору. Он может читать данные аккаунта, перехватывать методы приложения или отправлять данные на разрешённые домены.\n\n",
        languageCode: languageCode
    )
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
    let fullAccessWarning = package.manifest.permissions.contains(.nativeFullAccess) ? pluginText("⚠️ Full native access is disabled until you explicitly enable it after installation. It can read and change internal Mellowsgram state, intercept methods, and replace results.\n\n", "⚠️ Полный native-доступ будет выключен до отдельного подтверждения после установки. Он может читать и менять внутреннее состояние Mellowsgram, перехватывать методы и подменять результаты.\n\n", languageCode: languageCode) : ""
    let warning = pluginText("Install only plugins from authors you trust.\n\n", "Устанавливайте плагины только от авторов, которым доверяете.\n\n", languageCode: languageCode)
        + pluginDangerWarning(package.manifest, languageCode: languageCode)
        + fullAccessWarning
    let permissions = pluginPermissionsSummary(package.manifest, languageCode: languageCode)
    let alert = UIAlertController(title: "\(package.manifest.name) \(package.manifest.version)", message: warning + pluginText("Permissions:\n", "Разрешения:\n", languageCode: languageCode) + (permissions.isEmpty ? "—" : permissions), preferredStyle: .alert)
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
    let openSettings: (String) -> Void
    let showInfo: (String) -> Void
    let toggle: (String, Bool) -> Void
    let toggleSafeMode: (Bool) -> Void
    let toggleSwiftHooks: (Bool) -> Void
    let pickerDelegate: MellowsgramPluginPickerDelegate

    init(importFile: @escaping () -> Void, openSettings: @escaping (String) -> Void, showInfo: @escaping (String) -> Void, toggle: @escaping (String, Bool) -> Void, toggleSafeMode: @escaping (Bool) -> Void, toggleSwiftHooks: @escaping (Bool) -> Void, pickerDelegate: MellowsgramPluginPickerDelegate) {
        self.importFile = importFile
        self.openSettings = openSettings
        self.showInfo = showInfo
        self.toggle = toggle
        self.toggleSafeMode = toggleSafeMode
        self.toggleSwiftHooks = toggleSwiftHooks
        self.pickerDelegate = pickerDelegate
    }
}

private final class MellowsgramPluginSettingArguments {
    let update: (String, MellowsgramPluginSettingValue) -> Void
    let press: (String) -> Void

    init(update: @escaping (String, MellowsgramPluginSettingValue) -> Void, press: @escaping (String) -> Void) {
        self.update = update
        self.press = press
    }
}

private enum MellowsgramPluginSettingEntry: ItemListNodeEntry {
    case toggle(index: Int32, key: String, title: String, value: Bool)
    case slider(index: Int32, key: String, title: String, value: Double, min: Double, max: Double, step: Double)
    case button(index: Int32, key: String, title: String, enabled: Bool)

    var section: ItemListSectionId { return 0 }
    var stableId: Int32 {
        switch self {
        case let .toggle(index, _, _, _): return index
        case let .slider(index, _, _, _, _, _, _): return index
        case let .button(index, _, _, _): return index
        }
    }

    static func < (lhs: MellowsgramPluginSettingEntry, rhs: MellowsgramPluginSettingEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! MellowsgramPluginSettingArguments
        switch self {
        case let .toggle(_, key, title, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: value, sectionId: self.section, style: .blocks, updated: { arguments.update(key, .boolean($0)) })
        case let .slider(_, key, title, value, min, max, step):
            return MellowsgramPluginSliderItem(theme: presentationData.theme, title: title, min: min, max: max, step: step, value: value, sectionId: self.section, updated: { arguments.update(key, .number($0)) })
        case let .button(_, key, title, enabled):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, enabled: enabled, label: "", sectionId: self.section, style: .blocks, disclosureStyle: .none, action: { arguments.press(key) })
        }
    }
}

private func mellowsgramPluginSettingsController(context: AccountContext, pluginId: String) -> ViewController {
    let arguments = MellowsgramPluginSettingArguments(update: { key, value in
        MellowsgramPluginManager.shared.setSetting(pluginId: pluginId, key: key, value: value)
    }, press: { key in
        MellowsgramPluginManager.shared.pressSettingButton(pluginId: pluginId, key: key)
    })
    let signal = combineLatest(context.sharedContext.presentationData, MellowsgramPluginManager.shared.snapshots)
    |> deliverOnMainQueue
    |> map { presentationData, plugins -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let plugin = plugins.first(where: { $0.manifest.id == pluginId })
        let entries: [MellowsgramPluginSettingEntry] = (plugin?.manifest.settings ?? []).enumerated().compactMap { index, setting in
            switch setting.kind {
            case .toggle:
                guard case let .boolean(value)? = MellowsgramPluginManager.shared.settingValue(pluginId: pluginId, key: setting.id) else { return nil }
                return .toggle(index: Int32(index), key: setting.id, title: setting.title, value: value)
            case .slider:
                guard case let .number(value)? = MellowsgramPluginManager.shared.settingValue(pluginId: pluginId, key: setting.id),
                      let min = setting.min, let max = setting.max, let step = setting.step else { return nil }
                return .slider(index: Int32(index), key: setting.id, title: setting.title, value: value, min: min, max: max, step: step)
            case .button:
                return .button(index: Int32(index), key: setting.id, title: setting.title, enabled: plugin?.enabled ?? false)
            }
        }
        let state = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(plugin?.manifest.name ?? "Plugin"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let list = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: true)
        return (state, (list, arguments))
    }
    return ItemListController(context: context, state: signal)
}

private enum MellowsgramPluginEntry: ItemListNodeEntry {
    case safeMode(enabled: Bool)
    case swiftHooks(enabled: Bool)
    case importFile
    case warning
    case plugin(index: Int32, id: String, name: String, detail: String, enabled: Bool, hasSettings: Bool)

    var section: ItemListSectionId {
        switch self {
        case .safeMode, .swiftHooks, .importFile, .warning: return 0
        case .plugin: return 1
        }
    }

    var stableId: Int32 {
        switch self {
        case .safeMode: return 0
        case .swiftHooks: return 1
        case .importFile: return 2
        case .warning: return 3
        case let .plugin(index, _, _, _, _, _): return 100 + index
        }
    }

    static func < (lhs: MellowsgramPluginEntry, rhs: MellowsgramPluginEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! MellowsgramPluginControllerArguments
        let languageCode = presentationData.strings.primaryComponent.languageCode
        switch self {
        case let .safeMode(enabled):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: pluginText("Safe Mode", "Safe Mode", languageCode: languageCode), value: enabled, sectionId: self.section, style: .blocks, updated: arguments.toggleSafeMode)
        case let .swiftHooks(enabled):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: pluginText("Experimental Swift hooks", "Экспериментальные Swift-хуки", languageCode: languageCode), value: enabled, sectionId: self.section, style: .blocks, updated: arguments.toggleSwiftHooks)
        case .importFile:
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: pluginText("Import .plugin file", "Импортировать .plugin файл", languageCode: languageCode), label: "", sectionId: self.section, style: .blocks, disclosureStyle: .arrow, action: arguments.importFile)
        case .warning:
            return ItemListTextItem(presentationData: presentationData, text: .plain(pluginText("Plugins can access your account. Install only files you trust.", "Плагины могут получить доступ к аккаунту. Устанавливайте только проверенные файлы.", languageCode: languageCode)), sectionId: self.section)
        case let .plugin(_, id, name, detail, enabled, hasSettings):
            return MellowsgramPluginRowItem(theme: presentationData.theme, id: id, name: name, detail: detail, enabled: enabled, hasSettings: hasSettings, sectionId: self.section, toggle: { arguments.toggle(id, $0) }, openSettings: { arguments.openSettings(id) }, openInfo: { arguments.showInfo(id) })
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
    }, openSettings: { id in
        guard let controller = weakController else { return }
        (controller.navigationController as? NavigationController)?.pushViewController(mellowsgramPluginSettingsController(context: context, pluginId: id))
    }, showInfo: { id in
        guard let controller = weakController,
              let plugin = MellowsgramPluginManager.shared.installed().first(where: { $0.manifest.id == id }) else { return }
        let languageCode = context.sharedContext.currentPresentationData.with { $0 }.strings.primaryComponent.languageCode
        let description = plugin.manifest.description ?? "—"
        let permissions = pluginPermissionsSummary(plugin.manifest, languageCode: languageCode)
        var details = description
        details += "\n\nID: \(plugin.manifest.id)"
        details += "\n\(pluginText("Version", "Версия", languageCode: languageCode)): \(plugin.manifest.version)"
        details += "\n\n\(pluginDangerWarning(plugin.manifest, languageCode: languageCode))"
        details += "\(pluginText("Permissions", "Разрешения", languageCode: languageCode)):\n"
        details += (permissions.isEmpty ? "—" : permissions)
        if plugin.manifest.permissions.contains(.nativeFullAccess) {
            details += "\n\n\(pluginText("Full native access", "Полный native-доступ", languageCode: languageCode)): \(plugin.fullAccessEnabled ? pluginText("Enabled", "Включён", languageCode: languageCode) : pluginText("Disabled until separately approved", "Выключен до отдельного подтверждения", languageCode: languageCode))"
        }
        if let error = plugin.error {
            details += "\n\n\(pluginText("Error", "Ошибка", languageCode: languageCode)): \(error)"
        }
        if plugin.suspected {
            let safety = MellowsgramPluginManager.shared.safeModeState()
            details += "\n\n\(pluginText("Last incident", "Последний incident", languageCode: languageCode)): \(safety.incidentId ?? "—")"
            if let date = safety.incidentDate {
                details += "\n\(date.formatted(date: .abbreviated, time: .shortened))"
            }
            details += "\n\(pluginText("This plugin is only a likely culprit, not a confirmed diagnosis.", "Этот плагин только вероятный виновник, а не подтверждённая причина.", languageCode: languageCode))"
        }
        let alert = UIAlertController(title: plugin.manifest.name, message: details, preferredStyle: .alert)
        if plugin.manifest.permissions.contains(.nativeFullAccess) {
            let title = plugin.fullAccessEnabled ? pluginText("Disable full access", "Выключить полный доступ", languageCode: languageCode) : pluginText("Enable full access", "Включить полный доступ", languageCode: languageCode)
            alert.addAction(UIAlertAction(title: title, style: plugin.fullAccessEnabled ? .default : .destructive, handler: { _ in
                if plugin.fullAccessEnabled {
                    MellowsgramPluginManager.shared.setFullAccess(false, id: id)
                } else {
                    let confirmation = UIAlertController(title: pluginText("Dangerous permission", "Опасное разрешение", languageCode: languageCode), message: pluginText("This plugin will be able to inspect and change internal Mellowsgram state, register hooks, and replace method results. Enable it only if you trust the publisher.", "Плагин сможет читать и менять внутреннее состояние Mellowsgram, регистрировать хуки и подменять результаты методов. Включайте это только если доверяете автору.", languageCode: languageCode), preferredStyle: .alert)
                    confirmation.addAction(UIAlertAction(title: pluginText("Cancel", "Отмена", languageCode: languageCode), style: .cancel))
                    confirmation.addAction(UIAlertAction(title: pluginText("Enable", "Включить", languageCode: languageCode), style: .destructive, handler: { _ in
                        MellowsgramPluginManager.shared.setFullAccess(true, id: id)
                    }))
                    controller.present(confirmation, animated: true)
                }
            }))
        }
        alert.addAction(UIAlertAction(title: pluginText("Delete", "Удалить", languageCode: languageCode), style: .destructive, handler: { _ in
            MellowsgramPluginManager.shared.remove(id: id)
        }))
        alert.addAction(UIAlertAction(title: pluginText("Cancel", "Отмена", languageCode: languageCode), style: .cancel))
        controller.present(alert, animated: true)
    }, toggle: { id, enabled in
        MellowsgramPluginManager.shared.setEnabled(enabled, id: id)
    }, toggleSafeMode: { enabled in
        MellowsgramPluginManager.shared.setSafeMode(enabled)
    }, toggleSwiftHooks: { enabled in
        guard enabled, let controller = weakController else {
            MellowsgramPluginManager.shared.setExperimentalSwiftHooksEnabled(false)
            return
        }
        let languageCode = context.sharedContext.currentPresentationData.with { $0 }.strings.primaryComponent.languageCode
        let alert = UIAlertController(title: pluginText("Experimental Swift hooks", "Экспериментальные Swift-хуки", languageCode: languageCode), message: pluginText("Hooks can change internal application behavior and may cause crashes. Enable only for trusted plugins.", "Хуки могут менять внутреннюю работу приложения и вызывать сбои. Включайте только для доверенных плагинов.", languageCode: languageCode), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: pluginText("Cancel", "Отмена", languageCode: languageCode), style: .cancel, handler: { _ in
            MellowsgramPluginManager.shared.setExperimentalSwiftHooksEnabled(false)
        }))
        alert.addAction(UIAlertAction(title: pluginText("Enable", "Включить", languageCode: languageCode), style: .destructive, handler: { _ in
            MellowsgramPluginManager.shared.setExperimentalSwiftHooksEnabled(true)
        }))
        controller.present(alert, animated: true)
    }, pickerDelegate: pickerDelegate)

    let signal = combineLatest(context.sharedContext.presentationData, MellowsgramPluginManager.shared.snapshots, MellowsgramPluginManager.shared.safety)
    |> deliverOnMainQueue
    |> map { presentationData, plugins, safety -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let languageCode = presentationData.strings.primaryComponent.languageCode
        let entries: [MellowsgramPluginEntry] = [.safeMode(enabled: safety.safeModeEnabled), .swiftHooks(enabled: MellowsgramPluginManager.shared.experimentalSwiftHooksEnabled), .importFile, .warning] + plugins.enumerated().map { index, plugin in
            let status: String
            if safety.safeModeEnabled {
                status = pluginText("Blocked by Safe Mode", "Заблокирован Safe Mode", languageCode: languageCode)
            } else {
                status = plugin.enabled ? pluginText("Enabled", "Включён", languageCode: languageCode) : pluginText("Disabled", "Выключен", languageCode: languageCode)
            }
            let suspect = plugin.suspected ? pluginText(" · probably caused the crash", " · вероятно вызвал сбой", languageCode: languageCode) : ""
            return .plugin(index: Int32(index), id: plugin.manifest.id, name: plugin.manifest.name, detail: plugin.error ?? "\(plugin.manifest.version) · \(status)\(suspect)", enabled: plugin.enabled, hasSettings: !(plugin.manifest.settings ?? []).isEmpty)
        }
        let state = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(pluginText("Plugins", "Плагины", languageCode: languageCode)), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let list = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: true)
        return (state, (list, arguments))
    }
    let controller = ItemListController(context: context, state: signal)
    weakController = controller
    return controller
}
