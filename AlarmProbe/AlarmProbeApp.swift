import AVFoundation
import SwiftUI

@main
struct AlarmProbeApp: App {
    init() { Journal.note("приложение запущено, iOS \(UIDevice.current.systemVersion)") }

    var body: some Scene {
        WindowGroup { ContentView().task { await Probe.watch() } }
    }
}

struct ContentView: View {
    @Environment(\.scenePhase) private var phase
    @StateObject private var lens = Lens()
    @State private var mode = Mode.chain
    @State private var shooting = false
    @State private var text = ""

    var body: some View {
        NavigationStack {
            List {
                Section("1. Один раз") {
                    Button("Разрешить будильники") { run { await Probe.allow() } }
                    Button("Разрешить камеру") { run { _ = await AVCaptureDevice.requestAccess(for: .video) } }
                }
                Section("2. Звонок") {
                    Picker("Возврат", selection: $mode) { ForEach(Mode.allCases) { Text($0.title).tag($0) } }
                    Button("Позвонить через 15 секунд") { run { await Probe.start(mode, after: 15) } }
                    Button("Позвонить через 2 минуты") { run { await Probe.start(mode, after: 120) } }
                    Button("Задание выполнено, замолчать") { run { await Probe.finish() } }
                }
                Section("3. Ещё") {
                    Button("Камера") { shoot(Date()) }
                    Button("Сколько будильников можно поставить") { run { await Probe.limit() } }
                    ShareLink("Отправить журнал", item: Journal.file)
                    Button("Очистить журнал", role: .destructive) { Journal.clear(); refresh() }
                }
                Section("Журнал") { Text(text).font(.caption.monospaced()).textSelection(.enabled) }
            }
            .navigationTitle("Проба будильника")
        }
        .fullScreenCover(isPresented: $shooting, onDismiss: lens.close) { camera }
        .onChange(of: phase, initial: true) { _, now in
            Journal.note("экран: \(now)")
            guard now == .active else { return }
            refresh()
            let asked = UserDefaults.standard.double(forKey: "camera")
            guard asked > 0 else { return }
            UserDefaults.standard.removeObject(forKey: "camera")
            shoot(Date(timeIntervalSince1970: asked))
        }
    }

    private var camera: some View {
        ZStack(alignment: .bottom) {
            Preview(session: lens.session).ignoresSafeArea()
            Button("Снято, замолчать") {
                shooting = false
                run { await Probe.finish() }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding(.bottom, 32)
        }
    }

    private func shoot(_ asked: Date) {
        lens.open(asked: asked)
        shooting = true
    }

    private func run(_ work: @escaping () async -> Void) {
        Task { await work(); refresh() }
    }

    private func refresh() { text = Journal.read().split(separator: "\n").suffix(60).reversed().joined(separator: "\n") }
}
