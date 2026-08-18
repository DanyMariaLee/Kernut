//
//  KernutApp.swift
//  Kernut
//
//  Created by Marina Cohen on 18/8/2026.
//

import SwiftUI
import AppKit

@main
struct KernutApp: App {
    @NSApplicationDelegateAdaptor(KernutAppDelegate.self) private var appDelegate
    var body: some Scene { Settings { EmptyView() } }
}

@MainActor
final class KernutAppDelegate: NSObject, NSApplicationDelegate {
    private let model = KernutModel()
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = NSImage(named: "BrandIcon")
            button.image?.isTemplate = true
            button.imageScaling = .scaleProportionallyDown
            button.target = self
            button.action = #selector(togglePopover(_:))
            button.toolTip = "Kernut — AWS SSO session manager"
        }
        popover.behavior = .transient
        popover.contentSize = NSSize(width: 340, height: 460)
        popover.contentViewController = NSHostingController(rootView: ContentView(model: model).frame(width: 340))
    }

    @objc private func togglePopover(_ sender: Any?) {
        guard let button = statusItem.button else { return }
        if popover.isShown { popover.performClose(sender) } else { popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY) }
    }
}
