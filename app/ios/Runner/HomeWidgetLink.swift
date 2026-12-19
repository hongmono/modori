import Foundation
import WidgetKit

/// The app's side of the home-screen widgets in HomeWidgets/. The extension fetches and draws
/// by itself; the app only shares the hub address and says when the hub reported a change.
enum HomeWidgetLink {
  private static var shared: UserDefaults? {
    (Bundle.main.object(forInfoDictionaryKey: "ModoriAppGroup") as? String).flatMap(UserDefaults.init(suiteName:))
  }

  /// The widgets follow the hub the app is connected to.
  static func connect(_ base: String) {
    guard let shared, shared.string(forKey: "base") != base else { return }
    shared.set(base, forKey: "base")
    WidgetCenter.shared.reloadAllTimelines()
  }

  /// A change signal from the hub, by push or through the open app. The values are already new,
  /// so the next refresh does not ask the extensions for fresh ones, like Android's ask=false.
  static func changed() {
    shared?.set(Date().timeIntervalSince1970 + 60, forKey: "quietUntil")
    WidgetCenter.shared.reloadAllTimelines()
  }
}
