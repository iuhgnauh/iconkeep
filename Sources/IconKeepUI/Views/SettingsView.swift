import AppKit
import Combine
import IconKeepCore
import SwiftUI

@MainActor
private final class SettingsViewModel: ObservableObject {
    @Published var confirmReset = false
    @Published var resetFeedback: String?
    @Published var resetFailed = false
}

public struct SettingsView: View {
    @EnvironmentObject private var appState: AppState
    @StateObject private var vm = SettingsViewModel()

    public init() {}

    private var selectedLanguageLabel: String {
        switch appState.config.general.language {
        case "en": return "English"
        case "zh-Hans": return "简体中文"
        default: return L("theme.system")
        }
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(L("settings.title"))
                    .font(.system(size: 22, weight: .bold))
                    .textSelection(.enabled)

                IKCard(spacing: 4, padding: 14) {
                    IKCardHeader(L("settings.appearanceAndLang"))
                        .padding(.bottom, 4)

                    IKRow(horizontalPadding: 6, verticalPadding: 6) {
                        HStack {
                            Text(L("settings.appearance"))
                                .font(.system(size: 13, weight: .medium))
                                .textSelection(.enabled)
                            Spacer()
                            IKSegmentedPill(
                                options: [
                                    IKSegmentedOption(value: "system", title: L("theme.system")),
                                    IKSegmentedOption(value: "light", title: L("theme.light")),
                                    IKSegmentedOption(value: "dark", title: L("theme.dark"))
                                ],
                                selection: Binding(
                                    get: { appState.config.general.appearance },
                                    set: { appState.setAppearance($0) }
                                )
                            )
                        }
                    }
                    IKDivider()

                    IKRow(horizontalPadding: 6, verticalPadding: 6) {
                        HStack {
                            Text(L("settings.language"))
                                .font(.system(size: 13, weight: .medium))
                                .textSelection(.enabled)
                            Spacer()
                            IKMenuButton(
                                selectedLanguageLabel,
                                entries: [
                                    IKMenuEntry(title: L("theme.system"), selected: appState.config.general.language == "system") {
                                        appState.setLanguage("system")
                                    },
                                    IKMenuEntry(title: "English", selected: appState.config.general.language == "en") {
                                        appState.setLanguage("en")
                                    },
                                    IKMenuEntry(title: "简体中文", selected: appState.config.general.language == "zh-Hans") {
                                        appState.setLanguage("zh-Hans")
                                    }
                                ]
                            )
                        }
                    }
                }

                IKCard(spacing: 4, padding: 14) {
                    IKCardHeader(L("settings.compat.title"))
                        .padding(.bottom, 4)

                    IKRow(horizontalPadding: 6, verticalPadding: 6) {
                        IKToggleRow(
                            L("settings.autoHeal"),
                            info: L("settings.autoHeal.detail"),
                            isOn: Binding(
                                get: { appState.config.icons.autoHeal },
                                set: { appState.setIconAutoHeal($0) }
                            )
                        )
                    }
                    IKDivider()

                    IKRow(horizontalPadding: 6, verticalPadding: 6) {
                        IKToggleRow(
                            L("settings.deepCompatibility"),
                            info: L("settings.deepCompatibility.detail"),
                            isOn: Binding(
                                get: { appState.config.icons.deepCompatibility },
                                set: { appState.setDeepCompatibility($0) }
                            )
                        )
                    }
                }

                IKCard(spacing: 4, padding: 14) {
                    IKCardHeader(L("settings.tools.title"))
                        .padding(.bottom, 4)

                    IKRow(horizontalPadding: 6, verticalPadding: 6) {
                        HStack(spacing: 10) {
                            Circle()
                                .fill(appState.cliInstalled ? IKTheme.green : IKTheme.amber)
                                .frame(width: 7, height: 7)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L("settings.cli.title"))
                                    .font(.system(size: 13, weight: .medium))
                                Text(appState.cliInstalled ? L("settings.cli.synced") : L("settings.cli.missing"))
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            .textSelection(.enabled)
                            Spacer(minLength: 8)
                            IKButton(L("settings.cli.syncNow")) {
                                appState.syncCLIBinaryIfNeeded(force: true)
                                QuickToastHUD.show(appState.cliInstalled ? L("settings.cli.synced") : L("settings.cli.missing"))
                            }
                        }
                    }
                    IKDivider()

                    IKRow(horizontalPadding: 6, verticalPadding: 6) {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L("settings.reset.title"))
                                    .font(.system(size: 13, weight: .medium))
                                if let feedback = vm.resetFeedback {
                                    Text(feedback)
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(vm.resetFailed ? IKTheme.amber : IKTheme.green)
                                }
                            }
                            .textSelection(.enabled)
                            Spacer(minLength: 8)
                            IKButton(L("settings.reset.button"), tint: IKTheme.red) {
                                vm.confirmReset = true
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 42)
            .padding(.bottom, 22)
        }
        .background(IKTheme.canvas)
        .ignoresSafeArea(.container, edges: .top)
        .id(appState.config.general.language)
        .alert(L("settings.reset.button"), isPresented: $vm.confirmReset) {
            Button(L("common.cancel"), role: .cancel) {}
            Button(L("common.restore"), role: .destructive) {
                Task {
                    let options = appState.config.icons
                    let paths = appState.paths
                    let elevationPrompt = L("icons.elevation.prompt")
                    let summary = await SystemResetter.resetAll(
                        paths: paths,
                        loginItem: DefaultLoginItemResetter(),
                        restoreAppIcon: { record in
                            try IconApplier.restoreIcon(
                                forAppAt: record.appPath,
                                paths: paths,
                                options: options,
                                refreshCache: false,
                                elevationPrompt: elevationPrompt
                            )
                        }
                    )
                    appState.iconRefreshRevision &+= 1
                    appState.reloadFromDisk()
                    if summary.hasFailures {
                        vm.resetFailed = true
                        vm.resetFeedback = String(format: L("settings.reset.partialFailure"), summary.failures.joined(separator: "\n"))
                    } else {
                        vm.resetFailed = false
                        vm.resetFeedback = String(format: L("settings.reset.feedback"), summary.restoredAppIcons.count)
                    }
                }
            }
        } message: {
            Text(L("settings.reset.detail"))
        }
    }
}
