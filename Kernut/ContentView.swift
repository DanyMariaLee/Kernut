//
//  ContentView.swift
//  Kernut
//
//  Created by Marina Cohen on 18/8/2026.
//

import SwiftUI
import Combine
import AppKit

struct AWSProfile: Identifiable, Equatable {
    let id: String
    let name: String
    let region: String?
    let accountID: String?
    let ssoSession: String?
    let startURL: String?
    let ssoRegion: String?
    var isSSO: Bool { ssoSession != nil || startURL != nil }
}

struct CLIStatus {
    let executable: URL?
    let version: String?
    let error: String?
}

/// Persists a user-approved bookmark to the AWS configuration directory for sandboxed builds.
final class AWSFolderAccess {
    private let bookmarkKey = "awsFolderBookmark"

    func directoryURL() -> URL? {
        if let bookmark = UserDefaults.standard.data(forKey: bookmarkKey) {
            var stale = false
            if let url = try? URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope], relativeTo: nil, bookmarkDataIsStale: &stale),
               url.startAccessingSecurityScopedResource() {
                return url
            }
        }
        let fallback = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".aws", isDirectory: true)
        return FileManager.default.fileExists(atPath: fallback.path) ? fallback : nil
    }

    func store(url: URL) throws {
        let bookmark = try url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
        UserDefaults.standard.set(bookmark, forKey: bookmarkKey)
    }
}

enum SessionState { case valid, expiringSoon, expired, unknown }
extension SessionState {
    var color: Color { switch self { case .valid: return .green; case .expiringSoon: return .yellow; case .expired: return .red; case .unknown: return .gray } }
}
struct SessionStatus {
    let state: SessionState
    let expiry: Date?
    var label: String {
        guard let expiry else { return "Not authenticated" }
        let seconds = Int(expiry.timeIntervalSinceNow)
        if seconds <= 0 { return "Expired" }
        let minutes = max(1, seconds / 60)
        return minutes < 60 ? "\(minutes)m remaining" : "\(minutes / 60)h \(minutes % 60)m remaining"
    }
}

struct SSOCacheService {
    func status(for profile: AWSProfile, awsDirectory: URL? = nil) -> SessionStatus {
        guard profile.isSSO else { return SessionStatus(state: .unknown, expiry: nil) }
        let directory = (awsDirectory ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".aws")).appendingPathComponent("sso/cache")
        guard let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return SessionStatus(state: .unknown, expiry: nil) }
        let formatter = ISO8601DateFormatter()
        let candidates: [(Date, String?)] = files.compactMap { url in
            guard let data = try? Data(contentsOf: url), let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let startURL = object["startUrl"] as? String,
                  let value = object["expiresAt"] as? String, let expiry = formatter.date(from: value) else { return nil }
            return (expiry, startURL)
        }
        let matching = candidates.filter { profile.startURL == nil || $0.1 == nil || $0.1 == profile.startURL }
        guard let expiry = (matching.isEmpty ? candidates : matching).map({ $0.0 }).max() else { return SessionStatus(state: .unknown, expiry: nil) }
        let state: SessionState = expiry <= Date() ? .expired : expiry.timeIntervalSinceNow <= 15 * 60 ? .expiringSoon : .valid
        return SessionStatus(state: state, expiry: expiry)
    }
}

protocol AWSConfigReading {
    func profiles(from contents: String) -> [AWSProfile]
}

struct AWSConfigParser: AWSConfigReading {
    func profiles(from contents: String) -> [AWSProfile] {
        var profiles: [AWSProfile] = []
        var sessionRegions: [String: String] = [:]
        var current: String?
        var values: [String: String] = [:]

        func flush() {
            guard let section = current else { return }
            if section.hasPrefix("sso-session "), let region = values["sso_region"] { sessionRegions[String(section.dropFirst("sso-session ".count))] = region; return }
            guard section.hasPrefix("profile ") else { return }
            let name = String(section.dropFirst("profile ".count))
            profiles.append(AWSProfile(id: name, name: name,
                                       region: values["region"],
                                       accountID: values["sso_account_id"],
                                       ssoSession: values["sso_session"],
                                       startURL: values["sso_start_url"],
                                       ssoRegion: values["sso_region"]))
        }

        for rawLine in contents.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix(";") { continue }
            if line.hasPrefix("[") && line.hasSuffix("]") {
                flush(); current = String(line.dropFirst().dropLast()); values = [:]
            } else if let equals = line.firstIndex(of: "=") {
                let key = line[..<equals].trimmingCharacters(in: .whitespaces)
                let value = line[line.index(after: equals)...].trimmingCharacters(in: .whitespaces)
                values[key] = value
            }
        }
        flush()
        return profiles.map { profile in
            guard profile.ssoRegion == nil, let session = profile.ssoSession, let region = sessionRegions[session] else { return profile }
            return AWSProfile(id: profile.id, name: profile.name, region: profile.region, accountID: profile.accountID, ssoSession: profile.ssoSession, startURL: profile.startURL, ssoRegion: region)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

struct AWSCLIService {
    private let candidates = ["/opt/homebrew/bin/aws", "/usr/local/bin/aws", "/usr/bin/aws"]

    func detect() -> CLIStatus {
        let path = candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
        guard let path else { return CLIStatus(executable: nil, version: nil, error: "AWS CLI was not found") }
        let process = Process(); let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: path); process.arguments = ["--version"]; process.standardOutput = pipe; process.standardError = pipe
        do { try process.run(); process.waitUntilExit()
            let output = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let shortVersion = output?.split(separator: " ").first.map { $0.replacingOccurrences(of: "aws-cli/", with: "") }
            return CLIStatus(executable: URL(fileURLWithPath: path), version: shortVersion, error: process.terminationStatus == 0 ? nil : output)
        } catch { return CLIStatus(executable: URL(fileURLWithPath: path), version: nil, error: error.localizedDescription) }
    }

    func login(profile: String, completion: @escaping (Bool) -> Void) {
        guard let path = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else { completion(false); return }
        let process = Process(); process.executableURL = URL(fileURLWithPath: path); process.arguments = ["sso", "login", "--profile", profile]
        process.terminationHandler = { process in DispatchQueue.main.async { completion(process.terminationStatus == 0) } }
        do { try process.run() } catch { completion(false) }
    }

    func silentRefresh(profile: String) {
        guard let path = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else { return }
        let process = Process(); process.executableURL = URL(fileURLWithPath: path); process.arguments = ["sts", "get-caller-identity", "--profile", profile, "--no-cli-pager"]
        try? process.run()
    }
}

@MainActor
final class KernutModel: ObservableObject {
    @Published var profiles: [AWSProfile] = []
    @Published var cliStatus: CLIStatus?
    @Published var configError: String?
    @Published var isRefreshing = false
    @Published var sessionStatuses: [String: SessionStatus] = [:]
    @Published var loggingIn: Set<String> = []
    var overallStatus: SessionState {
        let states = sessionStatuses.values
        if states.contains(where: { $0.state == .expired || $0.state == .unknown }) { return .expired }
        if states.contains(where: { $0.state == .expiringSoon }) { return .expiringSoon }
        return states.isEmpty ? .unknown : .valid
    }
    @Published var keepSessionsRefreshed = UserDefaults.standard.bool(forKey: "keepSessionsRefreshed") {
        didSet { UserDefaults.standard.set(keepSessionsRefreshed, forKey: "keepSessionsRefreshed") }
    }
    private var statusTask: Task<Void, Never>?

    private let parser = AWSConfigParser()
    private let awsFolderAccess = AWSFolderAccess()
    @Published var needsAWSFolderAccess = false
    func refresh() {
        isRefreshing = true; configError = nil
        cliStatus = AWSCLIService().detect()
        guard let awsDirectory = awsFolderAccess.directoryURL() else {
            profiles = []
            needsAWSFolderAccess = true
            isRefreshing = false
            return
        }
        let url = awsDirectory.appendingPathComponent("config")
        needsAWSFolderAccess = false
        do { profiles = parser.profiles(from: try String(contentsOf: url, encoding: .utf8)); updateStatuses() }
        catch let error as NSError where error.code == NSFileNoSuchFileError { profiles = [] }
        catch { profiles = []; configError = "Could not read ~/.aws/config: \(error.localizedDescription)" }
        isRefreshing = false
    }
    func chooseAWSFolder() {
        let panel = NSOpenPanel()
        NSApp.activate(ignoringOtherApps: true)
        panel.title = "Choose your AWS configuration folder"
        panel.message = "Kernut needs access to the folder containing your AWS config and SSO cache. Usually this is ~/.aws."
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".aws")
        panel.level = .modalPanel
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try awsFolderAccess.store(url: url); refresh() }
        catch { configError = "Could not save AWS folder permission: \(error.localizedDescription)" }
    }
    func updateStatuses() {
        let awsDirectory = awsFolderAccess.directoryURL()
        sessionStatuses = Dictionary(uniqueKeysWithValues: profiles.map { ($0.id, SSOCacheService().status(for: $0, awsDirectory: awsDirectory)) })
        if keepSessionsRefreshed {
            for profile in profiles where profile.isSSO && sessionStatuses[profile.id]?.state == .expiringSoon && !loggingIn.contains(profile.id) { AWSCLIService().silentRefresh(profile: profile.name) }
        }
    }
    func login(profile: AWSProfile) {
        loggingIn.insert(profile.id)
        AWSCLIService().login(profile: profile.name) { [weak self] _ in
            guard let self else { return }
            self.loggingIn.remove(profile.id)
            self.updateStatuses()
        }
    }
    init() {
        refresh()
        statusTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                guard !Task.isCancelled else { return }
                self?.updateStatuses()
            }
        }
    }

    deinit { statusTask?.cancel() }
}

struct ContentView: View {
    @ObservedObject var model: KernutModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { VStack(alignment: .leading, spacing: 2) { Text("Kernut").font(.headline); Text("AWS SSO session manager").font(.caption2).foregroundStyle(.secondary) }; Spacer(); Button { model.refresh() } label: { Group { if model.isRefreshing { ProgressView().controlSize(.small) } else { Image(systemName: "arrow.clockwise") } }.frame(width: 22, height: 22).contentShape(Rectangle()) }.buttonStyle(.borderless).disabled(model.isRefreshing).help("Refresh profiles and session status") }
            Divider()
            if let cli = model.cliStatus, let version = cli.version {
                Label("AWS CLI \(version) detected", systemImage: "checkmark.circle")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let error = model.configError { Text(error).font(.caption).foregroundStyle(.red) }
            if model.needsAWSFolderAccess {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Allow access to your AWS folder to get started.").font(.caption)
                    Button("Choose AWS folder…") { model.chooseAWSFolder() }.buttonStyle(.bordered).controlSize(.small)
                }
            }
            Toggle("Allow automatic refresh", isOn: $model.keepSessionsRefreshed).toggleStyle(.checkbox).font(.caption).help("Kernut delegates refresh to the installed AWS CLI. It never stores credentials; AWS may require browser sign-in or MFA.")
            if model.profiles.isEmpty { ContentUnavailableView("No AWS profiles found", systemImage: "person.crop.circle.badge.questionmark", description: Text("Add profiles to ~/.aws/config to get started.")) }
            else { ForEach(model.profiles) { profile in
                let status = model.sessionStatuses[profile.id] ?? SessionStatus(state: .unknown, expiry: nil)
                HStack { Circle().fill(color(for: status.state)).frame(width: 9, height: 9)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(profile.name)
                        if profile.accountID != nil || profile.region != nil {
                            Text([profile.accountID, profile.region ?? profile.ssoRegion].compactMap { $0 }.joined(separator: " · ")).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    Spacer(); Text(profile.isSSO ? status.label : "Not an SSO profile").font(.caption).foregroundStyle(.secondary)
                    if profile.isSSO && status.state != .valid {
                        let actionTitle = model.loggingIn.contains(profile.id) ? "Signing in…" : (status.state == .valid || status.state == .expiringSoon ? "Refresh" : "Login")
                        Button(actionTitle) { model.login(profile: profile) }.buttonStyle(.bordered).controlSize(.small).disabled(model.loggingIn.contains(profile.id))
                    }
                }
            } }
            Divider()
            HStack { Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")").font(.caption2).foregroundStyle(.secondary); Spacer(); Button("Quit Kernut") { NSApp.terminate(nil) } }
        }
        .padding()
    }

    private func color(for state: SessionState) -> Color {
        state.color
    }
}

struct SettingsView: View {
    @ObservedObject var model: KernutModel
    var body: some View {
        Form {
            Section("Sessions") {
                Toggle("Allow automatic refresh", isOn: $model.keepSessionsRefreshed).font(.body)
                Text("Kernut asks the installed AWS CLI to refresh sessions nearing expiry. It never stores credentials; AWS may still request browser sign-in or MFA.").font(.body).foregroundStyle(.secondary)
            }
            Section("About") {
                Text("Kernut").font(.headline)
                Text("A local-first AWS SSO session manager for macOS.").font(.body).foregroundStyle(.secondary)
                Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1")").font(.caption).foregroundStyle(.secondary)
            }
        }.formStyle(.grouped).padding().frame(maxWidth: .infinity, alignment: .leading)
    }
}
