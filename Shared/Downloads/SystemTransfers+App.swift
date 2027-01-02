#if !os(tvOS)
import CinewispCore
#if os(macOS)
import AppKit
#else
import UIKit
#endif

extension SystemTransfers {
    /// The downloads of the app itself, which are prepared whenever it's about to sleep or end.
    static func following(store: DownloadStore) -> SystemTransfers {
        let transfers = SystemTransfers(store: store)
        transfers.followApp()
        return transfers
    }

    private func followApp() {
#if os(macOS)
        // A Mac app goes on behind other windows, and only stops when someone quits it.
        watch(NSApplication.willTerminateNotification) { $0.end() }
#else
        // The system may open the app in the background, only to say what arrived.
        sleep()
        // Once the app is in the background, the system puts off whatever it gets, so this must come before.
        watch(UIApplication.willResignActiveNotification) { transfers in
            let time = UIApplication.shared.beginBackgroundTask()
            let handingOver = transfers.sleep()
            Task {
                await handingOver?.value
                UIApplication.shared.endBackgroundTask(time)
            }
        }
        watch(UIApplication.didBecomeActiveNotification) { transfers in
            Task { await transfers.wakeUp() }
        }
#endif
    }

    private func watch(_ name: Notification.Name, _ act: @escaping @MainActor (SystemTransfers) -> Void) {
        // It stays for as long as the app runs.
        NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                if let self { act(self) }
            }
        }
    }
}
#endif
