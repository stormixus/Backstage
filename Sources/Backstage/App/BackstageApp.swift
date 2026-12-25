import BackCore
import BackIPC
import SwiftUI

@main
struct BackstageApp: App {
    @NSApplicationDelegateAdaptor(LaunchObserver.self) private var launchObserver
    private var portal: Portal { launchObserver.portal }
    var body: some Scene {
        Window("Backstage", id: "portal") {
            ContentView(portal: portal)
                .task {
                    guard CommandLine.arguments.contains("--check-ipc") else { return }
                    let login = LoginSettings.description(LoginItem().status)
                    FileHandle.standardOutput.write(Data("LOGIN_STATUS \(login)\n".utf8))
                    if Updates.configured {
                        FileHandle.standardOutput.write(Data("SPARKLE_CONFIGURED\n".utf8))
                    } else if !Updates.controller.updater.sessionInProgress {
                        FileHandle.standardOutput.write(Data("SPARKLE_IDLE\n".utf8))
                    }
                    var sample = Preferences()
                    sample.shortcuts[1] = sample.shortcuts[0]
                    if let data = try? sample.encoded(), await checkShortcuts(data) == sample.conflicts {
                        FileHandle.standardOutput.write(Data("IPC_OK\n".utf8))
                    }
                }
                .frame(minWidth: 800, minHeight: 600)
        }
        .defaultSize(width: 984, height: 704)
        MenuBarExtra("Backstage", systemImage: "square.3.layers.3d") {
            SuiteMenu(portal: portal)
        }
        Settings {
            PreferencesView(portal: portal)
        }
    }
}
