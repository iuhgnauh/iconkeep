import IconKeepCore
import SwiftUI

public struct MainView: View {
    @EnvironmentObject private var appState: AppState

    public init() {}

    public var body: some View {
        IconsView()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .id(appState.config.general.language)
    }
}
