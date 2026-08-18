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
        // Let macOS resolve the compiled app icon asset for the Dock and About panel.
        NSApp.applicationIconImage = NSImage(named: NSImage.applicationIconName)
        configureApplicationMenu()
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

    private func configureApplicationMenu() {
        let appMenu = NSMenu()
        let about = NSMenuItem(title: "About Kernut", action: #selector(showAbout), keyEquivalent: "")
        about.target = self
        appMenu.addItem(about)
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: "Hide Kernut", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h"))
        appMenu.addItem(NSMenuItem(title: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h"))
        appMenu.addItem(NSMenuItem(title: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: ""))
        appMenu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit Kernut", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenu.addItem(quit)

        let mainMenu = NSMenu()
        let appItem = NSMenuItem()
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)
        NSApp.mainMenu = mainMenu
    }

    @objc private func showAbout() {
        let credits = NSAttributedString(
            string: "A local-first AWS SSO session manager for macOS.\n\nKernut uses the AWS CLI already installed on your Mac and does not store AWS credentials. Session refresh follows AWS CLI behavior and may require browser sign-in or MFA.",
            attributes: [.font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)]
        )
        NSApp.orderFrontStandardAboutPanel(options: [
            .credits: credits,
            .applicationVersion: "Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")"
        ])
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func togglePopover(_ sender: Any?) {
        guard let button = statusItem.button else { return }
        if popover.isShown { popover.performClose(sender) } else { popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY) }
    }
}
