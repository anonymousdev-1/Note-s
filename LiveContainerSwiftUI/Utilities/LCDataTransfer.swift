//
//  LCDataTransfer.swift
//  LiveContainerSwiftUI
//
//  Export / Import of ALL app data (notes, guest apps, sandboxes, tweaks, settings)
//  into a single portable .zip archive, shared between the two bundles.
//
//  - Backups are saved automatically into Documents/Sauvegardes/ (visible in Files).
//  - If the app is killed or an error interrupts an operation, the operation
//    state is persisted and automatically resumed on next launch.
//

import SwiftUI
import UniformTypeIdentifiers

final class LCDataTransferEngine: ObservableObject {
    static let shared = LCDataTransferEngine()

    static let backupFolderName = "Sauvegardes"
    private static let stateFileName = ".operation-state.plist"
    private static let stagingFileName = ".import-staging.zip"

    @Published var busy = false
    @Published var operationLabel = ""
    @Published var progressFraction: Double?
    @Published var lastMessage: String?
    @Published var lastMessageIsError = false

    private var liveProgress: Progress?
    private var pollTimer: Timer?

    var backupDir: URL {
        LCPath.docPath.appendingPathComponent(Self.backupFolderName, isDirectory: true)
    }
    private var stateURL: URL { backupDir.appendingPathComponent(Self.stateFileName) }
    private var stagingURL: URL { backupDir.appendingPathComponent(Self.stagingFileName) }

    private enum StateKey {
        static let type = "type"        // "export" | "import"
        static let dest = "dest"        // output zip path
        static let started = "started"  // unix time
    }

    // MARK: - Export

    func startExport() {
        let dest = beginOperation(label: "Export", type: "export")
        runExport(dest: dest)
    }

    // MARK: - Import

    func startImport(from url: URL) {
        beginOperation(label: "Import", type: "import")
        runImport(source: url, resuming: false)
    }

    /// Resume an interrupted operation (called at every app launch).
    func resumeIfNeeded() {
        guard !busy else { return }
        let fm = FileManager.default
        guard fm.fileExists(atPath: stateURL.path) else { return }
        guard let dict = NSDictionary(contentsOf: stateURL) as? [String: String],
              let type = dict[StateKey.type] else {
            try? fm.removeItem(at: stateURL)
            return
        }
        let dest = dict[StateKey.dest] ?? ""
        if type == "export" {
            // A partial zip is unusable: restart the export into a fresh file.
            if !dest.isEmpty { try? fm.removeItem(atPath: dest) }
            let newDest = beginOperation(label: "Reprise — Export", type: "export")
            runExport(dest: newDest)
            postResumeNotice("Export interrompu — reprise automatique")
        } else if type == "import" {
            guard fm.fileExists(atPath: stagingURL.path) else {
                try? fm.removeItem(at: stateURL)
                return
            }
            beginOperation(label: "Reprise — Import", type: "import")
            runImport(source: stagingURL, resuming: true)
            postResumeNotice("Import interrompu — reprise automatique")
        }
    }

    // MARK: - Operation plumbing

    @discardableResult
    private func beginOperation(label: String, type: String) -> URL {
        busy = true
        operationLabel = label
        progressFraction = 0
        lastMessage = nil

        let fm = FileManager.default
        try? fm.createDirectory(at: backupDir, withIntermediateDirectories: true)
        let dest = backupDir.appendingPathComponent("Notes-Sauvegarde-\(Self.backupStamp()).zip")
        let state: [String: String] = [
            StateKey.type: type,
            StateKey.dest: dest.path,
            StateKey.started: "\(Int(Date().timeIntervalSince1970))",
        ]
        NSDictionary(dictionary: state).write(to: stateURL, atomically: true)
        startPolling()
        return dest
    }

    private func postResumeNotice(_ text: String) {
        // Informational only; the busy row already shows the live operation.
        operationLabel = text
    }

    private func runExport(dest: URL) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let fm = FileManager.default
            var errorText: String?
            do {
                try fm.createDirectory(at: self.backupDir, withIntermediateDirectories: true)
                let total = Self.directorySize(LCPath.docPath) + Self.directorySize(LCPath.lcGroupDocPath)
                let progress = Progress(totalUnitCount: max(total, 1))
                DispatchQueue.main.async { self.liveProgress = progress }
                let sources: [URL] = [LCPath.docPath, LCPath.lcGroupDocPath]
                let rc = LCArchiveDirectories(sources,
                                              ["Documents", "Group/Documents"],
                                              dest.path,
                                              progress)
                if rc != 0 {
                    errorText = "La création de la sauvegarde a échoué."
                }
            } catch {
                errorText = error.localizedDescription
            }

            DispatchQueue.main.async {
                self.finishOperation(success: errorText == nil,
                                     outputPath: dest,
                                     successMessage: "Sauvegarde enregistrée : \(dest.lastPathComponent) (dossier « \(Self.backupFolderName) »).",
                                     errorText: errorText)
            }
        }
    }

    private func runImport(source: URL, resuming: Bool) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let fm = FileManager.default
            var errorText: String?
            let staging = self.stagingURL
            let tmpDir = fm.temporaryDirectory
                .appendingPathComponent("LCImport-\(UUID().uuidString)", isDirectory: true)
            var scoped = false
            do {
                try fm.createDirectory(at: tmpDir, withIntermediateDirectories: true)

                let zipFile: URL
                if resuming {
                    zipFile = staging
                } else {
                    // Persist a copy first so a kill mid-extract can be resumed.
                    zipFile = staging
                    scoped = source.startAccessingSecurityScopedResource()
                    if fm.fileExists(atPath: zipFile.path) {
                        try fm.removeItem(at: zipFile)
                    }
                    try fm.copyItem(at: source, to: zipFile)
                    if scoped { source.stopAccessingSecurityScopedResource(); scoped = false }
                }

                let stagingExtract = tmpDir.appendingPathComponent("staging", isDirectory: true)
                try fm.createDirectory(at: stagingExtract, withIntermediateDirectories: true)
                let progress = Progress()
                DispatchQueue.main.async { self.liveProgress = progress }
                let rc = extract(zipFile.path, stagingExtract.path, progress)
                guard rc == 0 else {
                    throw NSError(domain: "LCDataTransfer", code: 1,
                                  userInfo: [NSLocalizedDescriptionKey: "Lecture de l'archive impossible (fichier invalide ?)."])
                }

                // Only relative prefixes are stored in the archive, so a backup
                // made on the old bundle imports into the new bundle as-is.
                let targets: [(String, URL)] = [
                    ("Documents", LCPath.docPath),
                    ("Group/Documents", LCPath.lcGroupDocPath),
                ]
                var merged = 0
                for (prefix, destination) in targets {
                    let srcDir = stagingExtract.appendingPathComponent(prefix, isDirectory: true)
                    var isDir: ObjCBool = false
                    if fm.fileExists(atPath: srcDir.path, isDirectory: &isDir), isDir.boolValue {
                        try Self.mergeDirectory(from: srcDir, to: destination,
                                                excludingTopLevel: [Self.backupFolderName])
                        merged += 1
                    }
                }
                if merged == 0 {
                    throw NSError(domain: "LCDataTransfer", code: 2,
                                  userInfo: [NSLocalizedDescriptionKey: "Aucune donnée connue trouvée dans ce fichier de sauvegarde."])
                }
            } catch {
                errorText = error.localizedDescription
            }
            if scoped { source.stopAccessingSecurityScopedResource() }

            DispatchQueue.main.async {
                self.finishOperation(success: errorText == nil,
                                     outputPath: nil,
                                     successMessage: "Données importées avec succès. Redémarre l'app pour que tout soit rechargé.",
                                     errorText: errorText,
                                     extraCleanup: { tmpDir in
                                         try? FileManager.default.removeItem(at: tmpDir)
                                         try? FileManager.default.removeItem(at: staging)
                                     })
            }
        }
    }

    private func finishOperation(success: Bool,
                                 outputPath: URL?,
                                 successMessage: String,
                                 errorText: String?,
                                 extraCleanup: (() -> Void)? = nil) {
        stopPolling()
        try? FileManager.default.removeItem(at: stateURL)
        extraCleanup?()
        if success {
            progressFraction = 1
        } else {
            if let outputPath { try? FileManager.default.removeItem(at: outputPath) }
        }
        liveProgress = nil
        busy = false
        postMessage(errorText ?? successMessage, error: !success, transient: false)
    }

    private func postMessage(_ text: String, error: Bool, transient: Bool) {
        if transient {
            // Resume notices are informational only, shown via progress label.
            operationLabel = "Reprise"
            return
        }
        lastMessageIsError = error
        lastMessage = text
    }

    private func startPolling() {
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in
            guard let self, self.busy, let progress = self.liveProgress else { return }
            let total = progress.totalUnitCount
            let fraction = total > 0 ? Double(progress.completedUnitCount) / Double(total) : 0
            self.progressFraction = min(max(fraction, 0), 1)
        }
    }

    private func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    // MARK: - Helpers

    static func backupStamp() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HH-mm"
        return formatter.string(from: Date())
    }

    /// Total bytes of regular files under `url` (symlinked dirs are skipped,
    /// matching what LCArchiveDirectories actually archives).
    static func directorySize(_ url: URL) -> Int64 {
        let fm = FileManager.default
        var total: Int64 = 0
        guard let enumerator = fm.enumerator(
            at: url,
            includingPropertiesForKeys: [.fileSizeKey, .isDirectoryKey, .isSymbolicLinkKey]
        ) else { return 0 }
        for case let fileURL as URL in enumerator {
            let values = try? fileURL.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey, .isSymbolicLinkKey])
            if values?.isSymbolicLink == true {
                enumerator.skipDescendants()
                continue
            }
            if values?.isDirectory != true, let size = values?.fileSize {
                total += Int64(size)
            }
        }
        return total
    }

    /// Recursively copies `src` over `dst`, merging directory trees and
    /// overwriting files that already exist. Top-level names in `excludingTopLevel`
    /// are skipped (e.g. the live Sauvegardes folder).
    static func mergeDirectory(from src: URL, to dst: URL, excludingTopLevel: Set<String> = []) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: dst, withIntermediateDirectories: true)
        let items = try fm.contentsOfDirectory(at: src, includingPropertiesForKeys: [.isDirectoryKey])
        for item in items {
            if excludingTopLevel.contains(item.lastPathComponent) { continue }
            let target = dst.appendingPathComponent(item.lastPathComponent)
            var itemIsDir: ObjCBool = false
            _ = fm.fileExists(atPath: item.path, isDirectory: &itemIsDir)
            if itemIsDir.boolValue {
                try mergeDirectory(from: item, to: target)
            } else {
                if fm.fileExists(atPath: target.path) {
                    try fm.removeItem(at: target)
                }
                try fm.copyItem(at: item, to: target)
            }
        }
    }
}

struct LCDataTransferSection: View {
    @ObservedObject private var engine = LCDataTransferEngine.shared

    @State private var confirmImport = false
    @State private var importing = false
    @State private var infoText = ""
    @State private var errorShow = false
    @State private var successShow = false

    var body: some View {
        Section("Données") {
            Button {
                engine.startExport()
            } label: {
                Label("Exporter toutes les données", systemImage: "square.and.arrow.up")
            }
            .disabled(engine.busy)

            Button {
                confirmImport = true
            } label: {
                Label("Importer des données", systemImage: "square.and.arrow.down")
            }
            .disabled(engine.busy)

            if engine.busy {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text(engine.operationLabel.isEmpty
                             ? "Opération en cours…"
                             : "\(engine.operationLabel) — \(Int(((engine.progressFraction ?? 0) * 100).rounded())) %")
                            .foregroundColor(.secondary)
                    }
                    if let fraction = engine.progressFraction {
                        ProgressView(value: min(max(fraction, 0), 1))
                    }
                }
            }
        }
        .onAppear {
            engine.resumeIfNeeded()
        }
        .onChange(of: engine.lastMessage) { message in
            guard let message, !message.isEmpty else { return }
            infoText = message
            if engine.lastMessageIsError {
                errorShow = true
            } else {
                successShow = true
            }
        }
        .alert("Importer des données ?", isPresented: $confirmImport) {
            Button("Importer") {
                importing = true
            }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Le contenu de la sauvegarde sera fusionné avec les données actuelles de l'app (notes, réglages, apps invitées). Les fichiers existants portant le même nom seront remplacés.")
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.zip], allowsMultipleSelection: false) { result in
            if case .success(let urls) = result, let url = urls.first {
                engine.startImport(from: url)
            }
        }
        .alert("Erreur", isPresented: $errorShow) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(infoText)
        }
        .alert("Succès", isPresented: $successShow) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(infoText)
        }
    }
}
