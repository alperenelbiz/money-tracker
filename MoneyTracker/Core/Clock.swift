import Foundation
import Observation
import UIKit

/// Today, watched rather than read once. A phone left open past midnight gets
/// no ordinary event, so the day is re-read on the system's significant-time
/// change (midnight, time zone, clock change) and whenever the app comes back
/// to the foreground.
@Observable
final class Clock {
    private(set) var today: Day = .today()
    private var observer: NSObjectProtocol?

    init() {
        observer = NotificationCenter.default.addObserver(
            forName: UIApplication.significantTimeChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    func refresh() {
        let now = Day.today()
        if now != today { today = now }
    }
}
