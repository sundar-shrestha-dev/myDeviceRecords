//
//  MyDeviceRecordsApp.swift
//  myDeviceRecords
//

import SwiftUI

@main
struct MyDeviceRecordsApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .platformWindowSizing()
        #if os(macOS)
        .commands {
            // Mac users expect these from the menu bar and keyboard, not only
            // from a toolbar button.
            CommandGroup(replacing: .newItem) {}
            SidebarCommands()
        }
        #endif
    }
}
