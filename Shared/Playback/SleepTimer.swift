import CinewispCore
import SwiftUI

/// When playback should stop by itself.
enum SleepTimer: Hashable {
    case off
    case minutes(Int)
    case endOfItem

    static let choices: [SleepTimer] = [.off, .minutes(15), .minutes(30), .minutes(45), .minutes(60), .endOfItem]

    func title(for item: JellyfinItem) -> String {
        switch self {
        case .off:
            return "Off"
        case .minutes(60):
            return "1 Hour"
        case .minutes(let minutes):
            return "\(minutes) Minutes"
        case .endOfItem:
            switch item.type {
            case "Audio":
                return "End of This Song"
            case "Episode":
                return "End of This Episode"
            case "Movie":
                return "End of This Movie"
            default:
                return "End of This Video"
            }
        }
    }

    var identifier: String {
        switch self {
        case .off:
            return "sleep-off"
        case .minutes(let minutes):
            return "sleep-\(minutes)"
        case .endOfItem:
            return "sleep-end"
        }
    }
}

struct SleepTimerChoices: View {
    let controller: PlaybackController

    var body: some View {
        ForEach(SleepTimer.choices, id: \.self) { timer in
            ChoiceButton(title: timer.title(for: controller.item), isSelected: controller.sleepTimer == timer) {
                controller.setSleepTimer(timer)
            }
            .accessibilityIdentifier(timer.identifier)
        }
    }
}
