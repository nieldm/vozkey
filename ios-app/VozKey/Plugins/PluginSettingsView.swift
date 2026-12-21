import SwiftUI

/// A plugin with settings of its own, shown in Ajustes > Plugins while it is on.
protocol ProvidesSettings: VozKeyPlugin {
    func settingsView() -> AnyView
}
