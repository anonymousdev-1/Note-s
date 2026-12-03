//
//  LCDataTransfer.swift
//  LiveContainerSwiftUI
//
//  Export / Import of ALL app data (notes, guest apps, sandboxes, tweaks, settings)
//  into a single portable .zip archive, shared between the two bundles.
//

import SwiftUI
import UniformTypeIdentifiers

struct LCDataTransferSection: View {
    @State private var busy = false
    @State private var confirmImport = false
    @State private var importing = false
    @State private var showExportPicker = false
    @State private var exportURL: URL?
    @State private var infoText = ""
    @State private var errorShow = false
    @State private var successShow = false
    @State private var operationLabel = ""
    @State private var progressFraction: Double?
    @State private var liveProgress: Progress?

    var body: some View {
        Section("Données") {
            Button {
                exportAllData()
            } label: {
                Label("Exporter toutes les données", systemImage: "square.and.arrow.up")
            }
            .disabled(busy)

            Button {
                confirmImport = true
            } label: {
                Label("Importer des données", systemImage: "square.and.arrow.down")
            }
            .disabled(busy)

            if busy {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text(operationLabel.isEmpty
                             ? "Opération en cours…"
                             : "\(operationLabel) — \(Int(((progressFraction ?? 0) * 100).rounded())) %")
                            .foregroundColor(.secondary)
                    }
                    if let fraction = progressFraction {
                        ProgressView(value: min(max(fraction, 0), 1))
                    }
                }
            }
        }
        .alert("Importer des données ?", isPresented: $confirmImport) {
            Button("Importer") { importing = true }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Le contenu de la sauvegarde sera fusionné avec les données actuelles de l'app (notes, réglages, apps invitées). Les fichiers existants portant le même nom seront remplacés.")
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.zip], allowsMultipleSelection: false) { result in
            if case .success(let urls) = result, let url = urls.first {
                startImport(from: url)
            }
        }
        .sheet(isPresented: $showExportPicker) {
            if let exportURL {
                LCExportDocumentPicker(url: exportURL,
                                       onPick: { _ in finishExport() },
                                       onCancel: { finishExport() })
                    .ignoresSafeArea()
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
        .onReceive(Timer.publish(every: 0.4, on: .main, in: .common).autoconnect()) { _ in
            guard busy, let progress = liveProgress else { return }
            let total = progress.totalUnitCount
            progressFraction = total > 0
                ? Double(progress.completedUnitCount) / Double(total)
                : 0
        }
    }

    // MARK: - Export

    private func exportAllData() {
        busy = true
        operationLabel = "Export"
        progressFraction = 0
        DispatchQueue.global(qos: .userInitiated).async {
            let fm = FileManager.default
            let tmpDir = fm.temporaryDirectory
                .appendingPathComponent("LCExport-\(UUID().uuidString)", isDirectory: true)
            var archiveURL: URL?
            var errorText: String?
            do {
                try fm.createDirectory(at: tmpDir, withIntermediateDirectories: true)
                archiveURL = tmpDir.appendingPathComponent("Notes-Sauvegarde-\(Self.backupStamp()).zip")
                let total = Self.directorySize(LCPath.docPath) + Self.directorySize(LCPath.lcGroupDocPath)
                let progress = Progress(totalUnitCount: total)
                DispatchQueue.main.async { self.liveProgress = progress }
                let sources: [URL] = [LCPath.docPath, LCPath.lcGroupDocPath]
                let rc = LCArchiveDirectories(sources,
                                              ["Documents", "Group/Documents"],
                                              archiveURL!.path,
                                              progress)
                if rc != 0 {
                    errorText = "La création de la sauvegarde a échoué."
                }
            } catch {
                errorText = error.localizedDescription
            }

            DispatchQueue.main.async {
                self.busy = false
                self.resetProgress()
                if let errorText {
                    Self.cleanup(tmpDir)
                    self.infoText = errorText
                    self.errorShow = true
                } else if let archiveURL {
                    self.exportURL = archiveURL
                    self.showExportPicker = true
                }
            }
        }
    }

    private func finishExport() {
        if let exportURL {
            Self.cleanup(exportURL.deletingLastPathComponent())
        }
        self.exportURL = nil
        infoText = "Sauvegarde exportée avec succès."
        successShow = true
    }

    // MARK: - Import

    private func startImport(from url: URL) {
        busy = true
        operationLabel = "Import"
        progressFraction = 0
        DispatchQueue.global(qos: .userInitiated).async {
            let fm = FileManager.default
            let tmpDir = fm.temporaryDirectory
                .appendingPathComponent("LCImport-\(UUID().uuidString)", isDirectory: true)
            var errorText: String?
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }

            do {
                try fm.createDirectory(at: tmpDir, withIntermediateDirectories: true)
                let zipCopy = tmpDir.appendingPathComponent("backup.zip")
                try fm.copyItem(at: url, to: zipCopy)
                let staging = tmpDir.appendingPathComponent("staging", isDirectory: true)
                try fm.createDirectory(at: staging, withIntermediateDirectories: true)
                // extract() fills totalUnitCount itself from the archive entries,
                // and copy_data reports read bytes into completedUnitCount.
                let progress = Progress()
                DispatchQueue.main.async { self.liveProgress = progress }
                let rc = extract(zipCopy.path, staging.path, progress)
                guard rc == 0 else {
                    throw NSError(domain: "LCDataTransfer", code: 1,
                                  userInfo: [NSLocalizedDescriptionKey: "Lecture de l'archive impossible (fichier invalide ?)."])
                }

                // Only relative prefixes are stored in the archive, so a backup made
                // on the old bundle can be imported into the new bundle as-is.
                let targets: [(String, URL)] = [
                    ("Documents", LCPath.docPath),
                    ("Group/Documents", LCPath.lcGroupDocPath),
                ]
                var merged = 0
                for (prefix, destination) in targets {
                    let srcDir = staging.appendingPathComponent(prefix, isDirectory: true)
                    var isDir: ObjCBool = false
                    if fm.fileExists(atPath: srcDir.path, isDirectory: &isDir), isDir.boolValue {
                        try Self.mergeDirectory(from: srcDir, to: destination)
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

            DispatchQueue.main.async {
                self.busy = false
                self.resetProgress()
                Self.cleanup(tmpDir)
                if let errorText {
                    self.infoText = errorText
                    self.errorShow = true
                } else {
                    self.infoText = "Données importées avec succès. Redémarre l'app pour que tout soit rechargé."
                    self.successShow = true
                }
            }
        }
    }

    private func resetProgress() {
        liveProgress = nil
        progressFraction = nil
        operationLabel = ""
    }

    // MARK: - Helpers

    /// Total bytes of regular files under `url` (symlinked dirs are skipped,
    /// matching what LCArchiveDirectories actually archives).
    private static func directorySize(_ url: URL) -> Int64 {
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

    /// Recursively copies `src` over `dst`, merging directory trees
    /// and overwriting files that already exist.
    private static func mergeDirectory(from src: URL, to dst: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: dst, withIntermediateDirectories: true)
        let items = try fm.contentsOfDirectory(at: src, includingPropertiesForKeys: [.isDirectoryKey])
        for item in items {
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

    private static func backupStamp() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HH-mm"
        return formatter.string(from: Date())
    }

    private static func cleanup(_ directory: URL) {
        try? FileManager.default.removeItem(at: directory)
    }
}

/// Share sheet for saving the backup archive anywhere in Files / iCloud / Dropbox.
struct LCExportDocumentPicker: UIViewControllerRepresentable {
    let url: URL
    var onPick: (URL) -> Void = { _ in }
    var onCancel: () -> Void = {}

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forExporting: [url], asCopy: true)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let parent: LCExportDocumentPicker
        init(_ parent: LCExportDocumentPicker) {
            self.parent = parent
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            parent.onPick(urls[0])
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            parent.onCancel()
        }
    }
}
