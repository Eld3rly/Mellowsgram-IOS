import Foundation
import CrashReporting

public enum MellowsgramPluginSafetyReason: String, Codable, Equatable {
    case manual
    case pluginCrash
}

public struct MellowsgramPluginSafetyState: Codable, Equatable {
    public var safeModeEnabled: Bool
    public var safeModeReason: MellowsgramPluginSafetyReason?
    public var suspectedPluginId: String?
    public var incidentId: String?
    public var incidentDate: Date?

    // Internal bookkeeping. Keeping it in the same atomic record means a crash
    // cannot leave the recovery cursor half-written.
    fileprivate var lastCrashReportReceivedAt: Date?
    fileprivate var notificationPending: Bool

    public init(safeModeEnabled: Bool = false, safeModeReason: MellowsgramPluginSafetyReason? = nil, suspectedPluginId: String? = nil, incidentId: String? = nil, incidentDate: Date? = nil) {
        self.safeModeEnabled = safeModeEnabled
        self.safeModeReason = safeModeReason
        self.suspectedPluginId = suspectedPluginId
        self.incidentId = incidentId
        self.incidentDate = incidentDate
        self.lastCrashReportReceivedAt = nil
        self.notificationPending = false
    }
}

struct MellowsgramPluginExecutionMarker: Codable, Equatable {
    let pluginId: String
    let pluginVersion: String
    let hookClass: String?
    let hookSelector: String?
    let phase: String
    let startedAt: Date
    let executionId: String
}

/// Owns the recovery state independently from the user's enabled-plugin list.
/// The marker is deliberately tiny and atomically replaced before every
/// plugin-controlled operation so an interrupted process can be diagnosed on
/// the next launch without loading any plugin JavaScript first.
public final class MellowsgramPluginSafetyCoordinator {
    private let stateURL: URL
    private let markerURL: URL
    private let lock = NSLock()
    private var state: MellowsgramPluginSafetyState

    public init(directory: URL, hasEnabledPlugins: Bool) {
        self.stateURL = directory.appendingPathComponent("plugin-safety.json")
        self.markerURL = directory.appendingPathComponent("plugin-execution-marker.json")

        let loaded: MellowsgramPluginSafetyState
        let hadState: Bool
        if let data = try? Data(contentsOf: self.stateURL),
           let decoded = try? JSONDecoder().decode(MellowsgramPluginSafetyState.self, from: data) {
            loaded = decoded
            hadState = true
        } else {
            loaded = MellowsgramPluginSafetyState()
            hadState = false
        }
        self.state = loaded

        // MetricKit reports can arrive after the process has terminated. A
        // report newer than our last cursor is enough to recover into Safe
        // Mode, but only when the app had logical plugins enabled.
        let latestReport: CrashReport? = (try? CrashReportStore.shared.reports())?.first(where: { !$0.isTestReport })
        if let latestReport {
            if !hadState {
                self.state.lastCrashReportReceivedAt = latestReport.receivedAt
            } else if hasEnabledPlugins, !self.state.safeModeEnabled,
                      self.state.lastCrashReportReceivedAt.map({ latestReport.receivedAt > $0 }) ?? true {
                self.enterCrashSafeModeLocked(suspectedPluginId: nil, incidentId: latestReport.id, date: latestReport.receivedAt)
            }
            self.state.lastCrashReportReceivedAt = latestReport.receivedAt
        }

        if hasEnabledPlugins,
           let data = try? Data(contentsOf: self.markerURL),
           let marker = try? JSONDecoder().decode(MellowsgramPluginExecutionMarker.self, from: data) {
            self.enterCrashSafeModeLocked(suspectedPluginId: marker.pluginId, incidentId: marker.executionId, date: marker.startedAt)
            try? FileManager.default.removeItem(at: self.markerURL)
        }
        self.writeStateLocked()
    }

    public var current: MellowsgramPluginSafetyState {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.state
    }

    public func setSafeMode(_ enabled: Bool) {
        self.lock.lock()
        self.state.safeModeEnabled = enabled
        self.state.safeModeReason = .manual
        if !enabled {
            self.state.notificationPending = false
        }
        self.writeStateLocked()
        self.lock.unlock()
    }

    public func begin(pluginId: String, pluginVersion: String, hookClass: String? = nil, hookSelector: String? = nil, phase: String) -> String {
        let marker = MellowsgramPluginExecutionMarker(
            pluginId: pluginId,
            pluginVersion: pluginVersion,
            hookClass: hookClass,
            hookSelector: hookSelector,
            phase: phase,
            startedAt: Date(),
            executionId: UUID().uuidString
        )
        self.lock.lock()
        if let data = try? JSONEncoder().encode(marker) {
            try? data.write(to: self.markerURL, options: .atomic)
        }
        self.lock.unlock()
        return marker.executionId
    }

    public func end(executionId: String) {
        self.lock.lock()
        if let data = try? Data(contentsOf: self.markerURL),
           let marker = try? JSONDecoder().decode(MellowsgramPluginExecutionMarker.self, from: data),
           marker.executionId == executionId {
            try? FileManager.default.removeItem(at: self.markerURL)
        }
        self.lock.unlock()
    }

    public func consumePendingIncident() -> MellowsgramPluginSafetyState? {
        self.lock.lock()
        defer { self.lock.unlock() }
        guard self.state.notificationPending else { return nil }
        self.state.notificationPending = false
        self.writeStateLocked()
        return self.state
    }

    private func readMarker() throws -> MellowsgramPluginExecutionMarker? {
        guard FileManager.default.fileExists(atPath: self.markerURL.path) else { return nil }
        return try JSONDecoder().decode(MellowsgramPluginExecutionMarker.self, from: Data(contentsOf: self.markerURL))
    }

    private func enterCrashSafeModeLocked(suspectedPluginId: String?, incidentId: String, date: Date) {
        self.state.safeModeEnabled = true
        self.state.safeModeReason = .pluginCrash
        self.state.suspectedPluginId = suspectedPluginId
        self.state.incidentId = incidentId
        self.state.incidentDate = date
        self.state.notificationPending = true
    }

    private func writeStateLocked() {
        guard let data = try? JSONEncoder().encode(self.state) else { return }
        try? data.write(to: self.stateURL, options: .atomic)
    }
}
