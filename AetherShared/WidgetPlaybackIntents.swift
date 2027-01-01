import Foundation
#if canImport(AppIntents)
import AppIntents
#endif
#if canImport(WidgetKit)
import WidgetKit
#endif

/// Bridge that connects in-process iOS 17+ AudioPlaybackIntent executions to the live AppState/AudioPlayerService.
final class AetherPlaybackBridge: @unchecked Sendable {
    static let shared = AetherPlaybackBridge()

    private let lock = NSLock()
    private var _handler: (@Sendable (String) async -> Void)?

    var handler: (@Sendable (String) async -> Void)? {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _handler
        }
        set {
            lock.lock()
            _handler = newValue
            lock.unlock()
        }
    }
}

#if canImport(AppIntents)
@available(iOS 17.0, *)
enum AetherWidgetCommand: String, AppEnum {
    case playPause = "playpause"
    case next = "next"
    case previous = "prev"
    case toggleLike = "like"
    case startWave = "wave"

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Команда Aether"

    static let caseDisplayRepresentations: [AetherWidgetCommand: DisplayRepresentation] = [
        .playPause: DisplayRepresentation(title: "Играть / Пауза"),
        .next: DisplayRepresentation(title: "Следующий трек"),
        .previous: DisplayRepresentation(title: "Предыдущий трек"),
        .toggleLike: DisplayRepresentation(title: "Нравится"),
        .startWave: DisplayRepresentation(title: "Моя волна")
    ]
}

@available(iOS 17.0, *)
struct AetherControlIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Управление Aether"
    static let description = IntentDescription("Управляет воспроизведением и Моей волной прямо с виджета.")

    @Parameter(title: "Команда", default: .playPause)
    var command: AetherWidgetCommand

    init() {
        self.command = .playPause
    }

    init(command: AetherWidgetCommand) {
        self.command = command
    }

    func perform() async throws -> some IntentResult {
        var handler = AetherPlaybackBridge.shared.handler
        if handler == nil {
            // In cold background launch on iOS 17+, give the app delegate / SwiftUI App init a moment to wire up
            for _ in 0..<8 {
                try? await Task.sleep(nanoseconds: 100_000_000)
                handler = AetherPlaybackBridge.shared.handler
                if handler != nil { break }
            }
        }

        if let handler {
            // handleWidgetCommand already calls syncWidgetImmediately() + reloadAllTimelines()
            await handler(command.rawValue)
        } else {
            WidgetSharedStore.savePendingAction(command.rawValue)
            #if canImport(WidgetKit)
            WidgetCenter.shared.reloadAllTimelines()
            #endif
        }

        return .result()
    }
}
#endif
