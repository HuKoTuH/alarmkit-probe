import ActivityKit
import AlarmKit
import AppIntents
import Foundation
import SwiftUI

struct ProbeMetadata: AlarmMetadata {}

/// How the next ring is arranged after a stop.
enum Mode: String, CaseIterable, Identifiable {
    /// All the rings are scheduled ahead and cancelled once the task is done.
    case chain
    /// Only one ring is scheduled, the stop intent schedules the next.
    case intent

    var id: String { rawValue }
    var title: String { self == .chain ? "Цепочкой заранее" : "По кнопке «Стоп»" }
}

enum Probe {
    static let gap: TimeInterval = 60
    static let returns = 5

    private static var mode: Mode {
        get { Mode(rawValue: UserDefaults.standard.string(forKey: "mode") ?? "") ?? .chain }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "mode") }
    }

    private static var running: Bool {
        get { UserDefaults.standard.bool(forKey: "running") }
        set { UserDefaults.standard.set(newValue, forKey: "running") }
    }

    static func allow() async {
        do {
            let state = try await AlarmManager.shared.requestAuthorization()
            Journal.note("разрешение: \(state)")
        } catch {
            Journal.note("разрешение, ошибка: \(error)")
        }
    }

    static func start(_ chosen: Mode, after delay: TimeInterval) async {
        await finish(quiet: true)
        mode = chosen
        running = true
        Journal.note("старт, \(chosen.rawValue), через \(Int(delay)) с")
        let first = Date().addingTimeInterval(delay)
        let count = chosen == .chain ? returns + 1 : 1
        for number in 0 ..< count {
            await ring(at: first.addingTimeInterval(gap * Double(number)), number: number)
        }
    }

    /// Called by the stop button. Whether it is called for the side button or a swipe is what the probe is for.
    static func stopped(_ alarm: String) async {
        guard running, mode == .intent else { return }
        let number = UserDefaults.standard.integer(forKey: "number") + 1
        UserDefaults.standard.set(number, forKey: "number")
        await ring(at: Date().addingTimeInterval(gap), number: number)
    }

    /// The task is done: nothing may ring any more.
    static func finish(quiet: Bool = false) async {
        running = false
        UserDefaults.standard.set(0, forKey: "number")
        let alarms = (try? AlarmManager.shared.alarms) ?? []
        for alarm in alarms {
            do {
                if alarm.state == .alerting { try AlarmManager.shared.stop(id: alarm.id) }
                try AlarmManager.shared.cancel(id: alarm.id)
            } catch {
                Journal.note("снять \(short(alarm.id)), ошибка: \(error)")
            }
        }
        if !quiet { Journal.note("задание выполнено, снято: \(alarms.count)") }
    }

    /// How many alarms one app may have: schedules them a day ahead until the system refuses.
    static func limit() async {
        await finish(quiet: true)
        var count = 0
        while count < 500 {
            guard await ring(at: Date().addingTimeInterval(86_400 + Double(count) * 60), number: count, quiet: true) else { break }
            count += 1
        }
        Journal.note("поставилось подряд: \(count)")
        await finish(quiet: true)
    }

    @discardableResult
    private static func ring(at date: Date, number: Int, quiet: Bool = false) async -> Bool {
        let id = UUID()
        let alert = AlarmPresentation.Alert(
            title: "Проба, звонок \(number + 1)",
            stopButton: AlarmButton(text: "Стоп", textColor: .white, systemImageName: "stop.fill"),
            secondaryButton: AlarmButton(text: "Снять фото", textColor: .white, systemImageName: "camera.fill"),
            secondaryButtonBehavior: .custom
        )
        let attributes = AlarmAttributes<ProbeMetadata>(
            presentation: AlarmPresentation(alert: alert),
            metadata: ProbeMetadata(),
            tintColor: .teal
        )
        let configuration = AlarmManager.AlarmConfiguration<ProbeMetadata>.alarm(
            schedule: .fixed(date),
            attributes: attributes,
            stopIntent: StopIntent(alarm: id.uuidString),
            secondaryIntent: OpenIntent(alarm: id.uuidString),
            sound: .default
        )
        do {
            _ = try await AlarmManager.shared.schedule(id: id, configuration: configuration)
            if !quiet { Journal.note("поставлен \(short(id)), звонок \(number + 1), на \(date.formatted(date: .omitted, time: .standard))") }
            return true
        } catch {
            Journal.note("не поставлен, звонок \(number + 1): \(error)")
            return false
        }
    }

    /// Writes down every change the system tells about, the state of each alarm included.
    static func watch() async {
        var before: [UUID: String] = [:]
        for await alarms in AlarmManager.shared.alarmUpdates {
            let now = Dictionary(uniqueKeysWithValues: alarms.map { ($0.id, "\($0.state)") })
            for (id, state) in now where before[id] != state { Journal.note("\(short(id)): \(state)") }
            for id in before.keys where now[id] == nil { Journal.note("\(short(id)): исчез") }
            before = now
        }
    }

    static func short(_ id: UUID) -> String { String(id.uuidString.prefix(4)) }
}

struct StopIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Стоп"
    static let isDiscoverable = false

    @Parameter(title: "Будильник") var alarm: String

    init() { alarm = "" }

    init(alarm: String) { self.alarm = alarm }

    func perform() async throws -> some IntentResult {
        Journal.note("\(alarm.prefix(4)): сработал «Стоп»")
        await Probe.stopped(alarm)
        return .result()
    }
}

struct OpenIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Снять фото"
    static let isDiscoverable = false
    static let openAppWhenRun = true

    @Parameter(title: "Будильник") var alarm: String

    init() { alarm = "" }

    init(alarm: String) { self.alarm = alarm }

    func perform() async throws -> some IntentResult {
        Journal.note("\(alarm.prefix(4)): нажали «Снять фото»")
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "camera")
        return .result()
    }
}
