//
//  LCTabView.swift
//  Note's
//
//  Root Gatekeeper (Passcode Lock + Local Apple Notes Decoy) & Modern iOS 26 Shell with Liquid Glass Dock
//

import Foundation
import Security
import SwiftUI
import UIKit

struct LCTabView: View {
    @State var errorShow = false
    @State var crashReportShow = false
    @State var errorInfo = ""

    @EnvironmentObject var sharedModel: SharedModel
    @EnvironmentObject var sceneDelegate: SceneDelegate
    @Environment(\.scenePhase) var scenePhase

    @ObservedObject private var security = NotesSecurityManager.shared
    @StateObject var downloadHelper = DownloadHelper()
    @State var shouldToggleMainWindowOpen = false
    @State private var didRunDiagnosticsAfterUnlock = false

    let pub = NotificationCenter.default.publisher(for: UIScene.didDisconnectNotification)

    var body: some View {
        ZStack {
            switch security.gateState {
            case .onboarding:
                PasscodeLockView(mode: .onboardingSetup)
                    .transition(.opacity)

            case .keypadLocked:
                PasscodeLockView(mode: .standardLock)
                    .transition(.opacity)

            case .decoyNotes:
                LocalAppleNotesDecoyView()
                    .transition(.opacity)

            case .unlocked:
                unlockedModernShell
                    .transition(.opacity.combined(with: .scale(scale: 0.985)))
            }

            // App-Switcher Multitasking Privacy Blur Overlay
            if security.showPrivacyBlur && security.gateState == .unlocked {
                ZStack {
                    Rectangle()
                        .fill(.ultraThinMaterial)
                        .ignoresSafeArea()

                    VStack(spacing: 12) {
                        Image(systemName: "note.text")
                            .font(.system(size: 40, weight: .medium))
                            .foregroundColor(Color(red: 0.96, green: 0.58, blue: 0.08))
                        Text("Note's")
                            .font(.system(size: 20, weight: .semibold, design: .rounded))
                            .foregroundColor(.primary)
                    }
                }
                .transition(.opacity)
                .zIndex(999)
            }
        }
        .downloadAlert(helper: downloadHelper)
        .environmentObject(downloadHelper)
        .alert("Erreur", isPresented: $errorShow) {
            Button("OK", role: .cancel) {}
            Button("Copier") {
                copyError()
            }
        } message: {
            Text(errorInfo)
        }
        .sheet(isPresented: $crashReportShow) {
            NavigationView {
                ScrollView {
                    Text(errorInfo)
                        .font(.system(size: 12, design: .monospaced))
                        .fixedSize(horizontal: false, vertical: false)
                        .textSelection(.enabled)
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        if #available(iOS 16.0, *) {
                            if let log = UserDefaults.lcShared().url(forKey: "LC32BitTranslationLayerLogFile") {
                                ShareLink(item: log)
                            } else {
                                ShareLink(item: errorInfo)
                            }
                        } else {
                            Button("Copier") { copyError() }
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Fermer") {
                            crashReportShow = false
                        }
                    }
                }
                .navigationTitle("Rapport")
                .navigationBarTitleDisplayMode(.inline)
            }
        }
        .task {
            closeDuplicatedWindow()
            checkTeamId()
            checkPrivateContainerBookmark()
        }
        .onChange(of: security.gateState) { newState in
            if newState == .unlocked && !didRunDiagnosticsAfterUnlock {
                didRunDiagnosticsAfterUnlock = true
                checkLastLaunchError()
                checkAndSaveBundleId()
                checkGetTaskAllow()
            }
        }
        .onChange(of: scenePhase) { newPhase in
            security.handleScenePhase(newPhase)
        }
        .onReceive(pub) { out in
            if let scene1 = sceneDelegate.window?.windowScene,
               let scene2 = out.object as? UIWindowScene,
               scene1 == scene2 {
                if shouldToggleMainWindowOpen {
                    DataManager.shared.model.mainWindowOpened = false
                }
            }
        }
        .onOpenURL { url in
            dispatchURL(url: url)
        }
    }

    // MARK: - Modern Unlocked Shell + 4-Icon Liquid Glass Dock

    private var unlockedModernShell: some View {
        ZStack(alignment: .bottom) {
            NotesAmbientWallpaper(theme: security.wallpaperTheme)

            ZStack {
                // Keep SpringBoardAppsView alive so 1-tap installs from Sources always run immediately
                SpringBoardAppsView()
                    .opacity(sharedModel.selectedTab == .apps ? 1 : 0)
                    .allowsHitTesting(sharedModel.selectedTab == .apps)

                if DataManager.shared.model.multiLCStatus != 2 && sharedModel.selectedTab == .sources {
                    ModernSourcesView()
                        .transition(.opacity)
                }

                if DataManager.shared.model.multiLCStatus != 2 && sharedModel.selectedTab == .tweaks {
                    ModernTweaksView()
                        .transition(.opacity)
                }

                if sharedModel.selectedTab == .settings {
                    ModernSettingsView()
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Floating 4-Icon Dock with Interactive Apple Liquid Glass Cursor
            LiquidGlassDock(
                selectedTab: $sharedModel.selectedTab,
                isSecondaryLC: DataManager.shared.model.multiLCStatus == 2
            )
            .padding(.bottom, 8)
            .ignoresSafeArea(.keyboard, edges: .bottom)
        }
        .onAppear {
            if !didRunDiagnosticsAfterUnlock {
                didRunDiagnosticsAfterUnlock = true
                checkLastLaunchError()
                checkAndSaveBundleId()
                checkGetTaskAllow()
            }
        }
    }

    // MARK: - LiveContainer Core Lifecycle & Deep Links

    func dispatchURL(url: URL) {
        // Certificate callback from SideStore/AltStore can also be stored immediately even if locked
        if url.host?.lowercased() == "certificate",
           let comps = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            let queryItems = comps.queryItems?.reduce(into: [String: String]()) { $0[$1.name.lowercased()] = $1.value } ?? [:]
            if let encodedCert = queryItems["cert"]?.removingPercentEncoding,
               let password = queryItems["password"],
               let certData = Data(base64Encoded: encodedCert) {
                LCUtils.appGroupUserDefault.set(certData, forKey: "LCCertificateData")
                LCUtils.appGroupUserDefault.set(password, forKey: "LCCertificatePassword")
                LCUtils.appGroupUserDefault.set(NSDate.now, forKey: "LCCertificateUpdateDate")
            }
        }

        repeat {
            if url.isFileURL {
                sharedModel.selectedTab = .apps
                break
            }
            if url.scheme?.lowercased() == "sidestore" {
                sharedModel.selectedTab = .apps
                break
            }
            guard let host = url.host?.lowercased() else {
                return
            }
            switch host {
            case "livecontainer-launch", "install", "open-web-page", "open-url":
                sharedModel.selectedTab = .apps
            case "certificate":
                sharedModel.selectedTab = .settings
            case "source":
                sharedModel.selectedTab = .sources
            default:
                return
            }
        } while false

        sharedModel.deepLink = url
    }

    func closeDuplicatedWindow() {
        if let session = sceneDelegate.window?.windowScene?.session, DataManager.shared.model.mainWindowOpened {
            UIApplication.shared.requestSceneSessionDestruction(session, options: nil) { e in
                print(e)
            }
        } else {
            shouldToggleMainWindowOpen = true
        }
        DataManager.shared.model.mainWindowOpened = true
    }

    func checkLastLaunchError() {
        var errorStr = UserDefaults.standard.string(forKey: "error")
        if errorStr == nil && UserDefaults.standard.bool(forKey: "SigningInProgress") {
            errorStr = "lc.signer.crashDuringSignErr".loc
            UserDefaults.standard.removeObject(forKey: "SigningInProgress")
        }
        guard let errorStr else { return }
        UserDefaults.standard.removeObject(forKey: "error")
        errorInfo = errorStr
        crashReportShow = true
    }

    func copyError() {
        UIPasteboard.general.string = errorInfo
    }

    func checkTeamId() {
        if let certificateTeamId = UserDefaults.standard.string(forKey: "LCCertificateTeamId") {
            if DataManager.shared.model.multiLCStatus != 2 { return }
            guard let primaryLCTeamId = Bundle.main.infoDictionary?["PrimaryLiveContainerTeamId"] as? String else { return }
            if certificateTeamId != primaryLCTeamId {
                errorInfo = "lc.settings.multiLC.teamIdMismatch".loc
                errorShow = true
            }
            return
        }
        guard let currentTeamId = LCSharedUtils.teamIdentifier() else { return }
        if DataManager.shared.model.multiLCStatus == 2 {
            guard let primaryLCTeamId = Bundle.main.infoDictionary?["PrimaryLiveContainerTeamId"] as? String else { return }
            if currentTeamId != primaryLCTeamId {
                errorInfo = "lc.settings.multiLC.teamIdMismatch".loc
                errorShow = true
                return
            }
        }
        UserDefaults.standard.set(currentTeamId, forKey: "LCCertificateTeamId")
    }

    func checkAndSaveBundleId() {
        if DataManager.shared.model.multiLCStatus == 2 {
            let scheme = UserDefaults.lcAppUrlScheme() ?? ""
            LCUtils.appGroupUserDefault.set(Bundle.main.bundleIdentifier, forKey: "LCBundleID.\(scheme)")
        }
        if UserDefaults.standard.bool(forKey: "LCBundleIdChecked") { return }

        let task = SecTaskCreateFromSelf(nil)
        guard let value = SecTaskCopyValueForEntitlement(task, "application-identifier" as CFString, nil),
              let appIdentifier = value.takeRetainedValue() as? String,
              let bundleId = Bundle.main.bundleIdentifier else {
            return
        }

        var correctBundleId = ""
        if appIdentifier.count > 11 {
            let startIndex = appIdentifier.index(appIdentifier.startIndex, offsetBy: 11)
            correctBundleId = String(appIdentifier[startIndex...])
        }
        if bundleId != correctBundleId {
            errorInfo = "lc.settings.bundleIdMismatch %@ %@".localizeWithFormat(bundleId, correctBundleId)
            errorShow = true
        }
        UserDefaults.standard.set(true, forKey: "LCBundleIdChecked")
    }

    func checkGetTaskAllow() {
        let task = SecTaskCreateFromSelf(nil)
        guard let value = SecTaskCopyValueForEntitlement(task, "get-task-allow" as CFString, nil),
              (value.takeRetainedValue() as? NSNumber)?.boolValue ?? false else {
            errorInfo = "lc.settings.notDevCert".loc
            errorShow = true
            return
        }
    }

    func checkPrivateContainerBookmark() {
        if sharedModel.multiLCStatus == 2 { return }
        if LCUtils.appGroupUserDefault.object(forKey: "LCLaunchExtensionPrivateDocBookmark") != nil { return }
        guard let bookmark = LCUtils.bookmark(for: LCPath.docPath) else { return }
        LCUtils.appGroupUserDefault.set(bookmark, forKey: "LCLaunchExtensionPrivateDocBookmark")
    }
}
