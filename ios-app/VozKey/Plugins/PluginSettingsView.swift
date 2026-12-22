import SwiftUI

/// A plugin with settings of its own, shown in Ajustes > Plugins while it is on, below «Activado».
/// The view gives its own `Section`s.
protocol ProvidesSettings: VozKeyPlugin {
    func settingsView() -> AnyView
}
