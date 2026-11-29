//
//  LocalNotesStore.swift
//  Note's
//
//  100% Local-Only Apple Notes Persistence Engine (Zero iCloud / Zero CloudKit)
//

import Foundation
import SwiftUI

struct LocalNoteFolder: Identifiable, Codable, Hashable {
    var id: UUID
    var name: String
    var systemImage: String
    var createdAt: Date

    static let defaultNotesFolderID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
}

struct LocalNoteItem: Identifiable, Codable, Hashable {
    var id: UUID
    var folderID: UUID
    var content: String
    var isPinned: Bool
    var isDeleted: Bool
    var createdAt: Date
    var updatedAt: Date

    var displayTitle: String {
        let lines = content
            .split(separator: "\n", omittingEmptySubsequences: true)
            .map { String($0).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard let first = lines.first else { return "Nouvelle note" }
        let cleaned = first
            .replacingOccurrences(of: "☐ ", with: "")
            .replacingOccurrences(of: "☑ ", with: "")
            .replacingOccurrences(of: "• ", with: "")
        return cleaned.isEmpty ? "Nouvelle note" : cleaned
    }

    var previewSubtitle: String {
        let lines = content
            .split(separator: "\n", omittingEmptySubsequences: true)
            .map { String($0).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard lines.count > 1 else { return "Aucun texte supplémentaire" }
        return lines[1]
    }
}

@MainActor
final class LocalNotesStore: ObservableObject {
    static let shared = LocalNotesStore()

    @Published var folders: [LocalNoteFolder] = []
    @Published var notes: [LocalNoteItem] = []

    private struct LocalDatabase: Codable {
        var folders: [LocalNoteFolder]
        var notes: [LocalNoteItem]
    }

    private let storageFileName = "local_notes_on_device_v1.json"

    private init() {
        loadFromLocalDisk()
    }

    private var localStorageURL: URL? {
        guard let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        let folder = appSupport.appendingPathComponent("LocalNotesOnDevice", isDirectory: true)
        if !FileManager.default.fileExists(atPath: folder.path) {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            // Explicitly exclude from any iCloud/iTunes backup — strictly local on iPhone
            var resourceValues = URLResourceValues()
            resourceValues.isExcludedFromBackup = true
            var mutableFolder = folder
            try? mutableFolder.setResourceValues(resourceValues)
        }
        return folder.appendingPathComponent(storageFileName)
    }

    func loadFromLocalDisk() {
        if let url = localStorageURL,
           let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode(LocalDatabase.self, from: data) {
            self.folders = decoded.folders
            self.notes = decoded.notes
            ensureDefaultFolder()
            return
        }

        // First launch: create local-only default folder + natural starter notes
        let defaultFolder = LocalNoteFolder(
            id: LocalNoteFolder.defaultNotesFolderID,
            name: "Notes",
            systemImage: "folder",
            createdAt: Date()
        )
        let now = Date()
        let starter1 = LocalNoteItem(
            id: UUID(),
            folderID: LocalNoteFolder.defaultNotesFolderID,
            content: "Liste de courses\n☐ Pain frais\n☐ Café en grains\n☐ Fruits de saison\n☑ Eau pétillante",
            isPinned: true,
            isDeleted: false,
            createdAt: now.addingTimeInterval(-7200),
            updatedAt: now.addingTimeInterval(-3600)
        )
        let starter2 = LocalNoteItem(
            id: UUID(),
            folderID: LocalNoteFolder.defaultNotesFolderID,
            content: "Idées & mémos\n• Penser à réserver le restaurant pour samedi soir\n• Vérifier les horaires du train\n• Lecture recommandée ce mois-ci",
            isPinned: false,
            isDeleted: false,
            createdAt: now.addingTimeInterval(-86400 * 2),
            updatedAt: now.addingTimeInterval(-86400 * 2)
        )

        self.folders = [defaultFolder]
        self.notes = [starter1, starter2]
        saveToLocalDisk()
    }

    private func ensureDefaultFolder() {
        if !folders.contains(where: { $0.id == LocalNoteFolder.defaultNotesFolderID }) {
            folders.insert(
                LocalNoteFolder(
                    id: LocalNoteFolder.defaultNotesFolderID,
                    name: "Notes",
                    systemImage: "folder",
                    createdAt: Date()
                ),
                at: 0
            )
        }
    }

    func saveToLocalDisk() {
        guard let url = localStorageURL else { return }
        let db = LocalDatabase(folders: folders, notes: notes)
        if let data = try? JSONEncoder().encode(db) {
            try? data.write(to: url, options: [.atomic])
            var rv = URLResourceValues()
            rv.isExcludedFromBackup = true
            var mutableURL = url
            try? mutableURL.setResourceValues(rv)
        }
    }

    // MARK: - Queries

    var activeNotesCount: Int {
        notes.filter { !$0.isDeleted }.count
    }

    var deletedNotesCount: Int {
        notes.filter { $0.isDeleted }.count
    }

    func countForFolder(_ folderID: UUID) -> Int {
        notes.filter { !$0.isDeleted && $0.folderID == folderID }.count
    }

    // MARK: - CRUD Operations

    @discardableResult
    func createNote(in folderID: UUID? = nil, initialText: String = "") -> LocalNoteItem {
        let targetFolder = folderID ?? LocalNoteFolder.defaultNotesFolderID
        let item = LocalNoteItem(
            id: UUID(),
            folderID: targetFolder,
            content: initialText,
            isPinned: false,
            isDeleted: false,
            createdAt: Date(),
            updatedAt: Date()
        )
        notes.insert(item, at: 0)
        saveToLocalDisk()
        return item
    }

    func updateNoteContent(id: UUID, newContent: String) {
        guard let idx = notes.firstIndex(where: { $0.id == id }) else { return }
        if notes[idx].content != newContent {
            notes[idx].content = newContent
            notes[idx].updatedAt = Date()
            saveToLocalDisk()
        }
    }

    func togglePin(id: UUID) {
        guard let idx = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[idx].isPinned.toggle()
        saveToLocalDisk()
    }

    func moveNote(id: UUID, toFolder folderID: UUID) {
        guard let idx = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[idx].folderID = folderID
        notes[idx].isDeleted = false
        notes[idx].updatedAt = Date()
        saveToLocalDisk()
    }

    func softDeleteNote(id: UUID) {
        guard let idx = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[idx].isDeleted = true
        notes[idx].isPinned = false
        notes[idx].updatedAt = Date()
        saveToLocalDisk()
    }

    func restoreNote(id: UUID) {
        guard let idx = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[idx].isDeleted = false
        notes[idx].updatedAt = Date()
        saveToLocalDisk()
    }

    func permanentlyDeleteNote(id: UUID) {
        notes.removeAll { $0.id == id }
        saveToLocalDisk()
    }

    func emptyTrash() {
        notes.removeAll { $0.isDeleted }
        saveToLocalDisk()
    }

    func addFolder(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let folder = LocalNoteFolder(
            id: UUID(),
            name: trimmed,
            systemImage: "folder",
            createdAt: Date()
        )
        folders.append(folder)
        saveToLocalDisk()
    }

    func deleteFolder(_ folder: LocalNoteFolder) {
        guard folder.id != LocalNoteFolder.defaultNotesFolderID else { return }
        for idx in notes.indices where notes[idx].folderID == folder.id {
            notes[idx].folderID = LocalNoteFolder.defaultNotesFolderID
        }
        folders.removeAll { $0.id == folder.id }
        saveToLocalDisk()
    }

    func removeIfEmpty(id: UUID) {
        guard let idx = notes.firstIndex(where: { $0.id == id }) else { return }
        if notes[idx].content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            notes.remove(at: idx)
            saveToLocalDisk()
        }
    }
}
