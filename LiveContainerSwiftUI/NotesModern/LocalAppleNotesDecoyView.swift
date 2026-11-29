//
//  LocalAppleNotesDecoyView.swift
//  Note's
//
//  Authentic Apple Notes Decoy Experience (100% Local on iPhone — No iCloud)
//

import SwiftUI
import UIKit

private let appleNotesAccent = Color(red: 0.96, green: 0.63, blue: 0.08)

enum LocalNotesFilterScope: Hashable {
    case allNotes
    case folder(UUID)
    case recentlyDeleted
}

struct LocalAppleNotesDecoyView: View {
    @ObservedObject var store = LocalNotesStore.shared
    @ObservedObject var security = NotesSecurityManager.shared

    @State private var selectedScope: LocalNotesFilterScope? = .allNotes
    @State private var searchText: String = ""
    @State private var showingNewFolderAlert = false
    @State private var newFolderName = ""
    @State private var activeEditorNoteID: UUID? = nil
    @State private var showingEditorSheet = false
    @State private var showingUnlockKeypadSheet = false

    var body: some View {
        NavigationView {
            LocalNotesFolderSidebar(
                selectedScope: $selectedScope,
                showingNewFolderAlert: $showingNewFolderAlert,
                onCreateQuickNote: {
                    let created = store.createNote(in: LocalNoteFolder.defaultNotesFolderID)
                    activeEditorNoteID = created.id
                    showingEditorSheet = true
                },
                onSecretHeaderHold: {
                    let impact = UIImpactFeedbackGenerator(style: .rigid)
                    impact.impactOccurred()
                    showingUnlockKeypadSheet = true
                }
            )
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .tint(appleNotesAccent)
        .accentColor(appleNotesAccent)
        .alert("Nouveau dossier", isPresented: $showingNewFolderAlert) {
            TextField("Nom du dossier", text: $newFolderName)
            Button("Annuler", role: .cancel) {
                newFolderName = ""
            }
            Button("Enregistrer") {
                store.addFolder(name: newFolderName)
                newFolderName = ""
            }
        } message: {
            Text("Ce dossier sera enregistré uniquement en local sur votre iPhone.")
        }
        .sheet(isPresented: $showingEditorSheet, onDismiss: {
            if let noteID = activeEditorNoteID {
                store.removeIfEmpty(id: noteID)
                activeEditorNoteID = nil
            }
        }) {
            if let noteID = activeEditorNoteID {
                NavigationView {
                    LocalNoteEditorView(noteID: noteID, onDismissEditor: {
                        showingEditorSheet = false
                    })
                }
                .tint(appleNotesAccent)
                .accentColor(appleNotesAccent)
            }
        }
        .fullScreenCover(isPresented: $showingUnlockKeypadSheet) {
            ZStack(alignment: .topTrailing) {
                PasscodeLockView(mode: .unlockFromDecoy {
                    showingUnlockKeypadSheet = false
                })
                Button {
                    showingUnlockKeypadSheet = false
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(.primary.opacity(0.75))
                        .frame(width: 34, height: 34)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .padding(.top, 16)
                .padding(.trailing, 20)
            }
        }
    }
}

// MARK: - Folders Root ("Sur mon iPhone")

private struct LocalNotesFolderSidebar: View {
    @ObservedObject var store = LocalNotesStore.shared
    @ObservedObject var security = NotesSecurityManager.shared

    @Binding var selectedScope: LocalNotesFilterScope?
    @Binding var showingNewFolderAlert: Bool
    var onCreateQuickNote: () -> Void
    var onSecretHeaderHold: () -> Void

    @State private var folderSearchText = ""

    var body: some View {
        ZStack(alignment: .bottom) {
            List {
                Section {
                    NavigationLink(
                        tag: LocalNotesFilterScope.allNotes,
                        selection: $selectedScope
                    ) {
                        LocalNotesListScreen(
                            scope: .allNotes,
                            title: "Toutes les notes",
                            onSecretHeaderHold: onSecretHeaderHold
                        )
                    } label: {
                        folderRow(
                            icon: "folder",
                            title: "Toutes sur mon iPhone",
                            count: store.activeNotesCount
                        )
                    }

                    ForEach(store.folders) { folder in
                        NavigationLink(
                            tag: LocalNotesFilterScope.folder(folder.id),
                            selection: $selectedScope
                        ) {
                            LocalNotesListScreen(
                                scope: .folder(folder.id),
                                title: folder.name,
                                onSecretHeaderHold: onSecretHeaderHold
                            )
                        } label: {
                            folderRow(
                                icon: folder.systemImage,
                                title: folder.name,
                                count: store.countForFolder(folder.id)
                            )
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            if folder.id != LocalNoteFolder.defaultNotesFolderID {
                                Button(role: .destructive) {
                                    store.deleteFolder(folder)
                                } label: {
                                    Label("Supprimer", systemImage: "trash")
                                }
                            }
                        }
                    }

                    if store.deletedNotesCount > 0 {
                        NavigationLink(
                            tag: LocalNotesFilterScope.recentlyDeleted,
                            selection: $selectedScope
                        ) {
                            LocalNotesListScreen(
                                scope: .recentlyDeleted,
                                title: "Supprimées récemment",
                                onSecretHeaderHold: onSecretHeaderHold
                            )
                        } label: {
                            folderRow(
                                icon: "trash",
                                title: "Supprimées récemment",
                                count: store.deletedNotesCount
                            )
                        }
                    }
                } header: {
                    HStack(spacing: 6) {
                        Text("Sur mon iPhone")
                            .font(.system(size: 19, weight: .bold))
                            .foregroundColor(.primary)
                            .textCase(nil)
                            .onLongPressGesture(minimumDuration: 1.1) {
                                onSecretHeaderHold()
                            }
                        Spacer()
                    }
                    .padding(.bottom, 4)
                } footer: {
                    Text("Stockage 100 % local sur cet appareil • Aucune synchronisation iCloud")
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary.opacity(0.75))
                }
            }
            .listStyle(.insetGrouped)
            .searchable(text: $folderSearchText, prompt: "Rechercher")
            .onChange(of: folderSearchText) { newValue in
                if security.checkSecretUnlockFromNotesSearch(newValue) {
                    folderSearchText = ""
                }
            }

            // Bottom Apple Notes Toolbar
            HStack {
                Button {
                    showingNewFolderAlert = true
                } label: {
                    Image(systemName: "folder.badge.plus")
                        .font(.system(size: 20, weight: .regular))
                        .foregroundColor(appleNotesAccent)
                }

                Spacer()

                Text("\(store.activeNotesCount) note\(store.activeNotesCount > 1 ? "s" : "")")
                    .font(.system(size: 12, weight: .regular))
                    .foregroundColor(.secondary)

                Spacer()

                Button {
                    onCreateQuickNote()
                } label: {
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 20, weight: .regular))
                        .foregroundColor(appleNotesAccent)
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 12)
            .background(.ultraThinMaterial)
            .overlay(alignment: .top) {
                Divider().opacity(0.45)
            }
        }
        .navigationTitle("Dossiers")
    }

    private func folderRow(icon: String, title: String, count: Int) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .medium))
                .foregroundColor(appleNotesAccent)
                .frame(width: 24)
            Text(title)
                .font(.system(size: 16.5, weight: .regular))
                .foregroundColor(.primary)
            Spacer()
            Text("\(count)")
                .font(.system(size: 16, weight: .regular))
                .foregroundColor(.secondary)
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Notes List inside Folder / All Notes

private struct LocalNotesListScreen: View {
    @ObservedObject var store = LocalNotesStore.shared
    @ObservedObject var security = NotesSecurityManager.shared

    let scope: LocalNotesFilterScope
    let title: String
    var onSecretHeaderHold: () -> Void

    @State private var searchText: String = ""
    @State private var selectedNoteIDForPush: UUID? = nil
    @State private var moveTargetNoteID: UUID? = nil
    @State private var showMoveFolderDialog = false

    private var filteredNotes: [LocalNoteItem] {
        let base: [LocalNoteItem]
        switch scope {
        case .allNotes:
            base = store.notes.filter { !$0.isDeleted }
        case .folder(let fid):
            base = store.notes.filter { !$0.isDeleted && $0.folderID == fid }
        case .recentlyDeleted:
            base = store.notes.filter { $0.isDeleted }
        }

        let sorted = base.sorted { $0.updatedAt > $1.updatedAt }
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return sorted }
        return sorted.filter {
            $0.content.localizedCaseInsensitiveContains(trimmed)
        }
    }

    private var pinnedNotes: [LocalNoteItem] {
        guard scope != .recentlyDeleted else { return [] }
        return filteredNotes.filter { $0.isPinned }
    }

    private var todayNotes: [LocalNoteItem] {
        let unpinned = scope == .recentlyDeleted ? filteredNotes : filteredNotes.filter { !$0.isPinned }
        return unpinned.filter { Calendar.current.isDateInToday($0.updatedAt) }
    }

    private var recentWeekNotes: [LocalNoteItem] {
        let unpinned = scope == .recentlyDeleted ? filteredNotes : filteredNotes.filter { !$0.isPinned }
        let sevenDaysAgo = Date().addingTimeInterval(-86400 * 7)
        return unpinned.filter {
            !Calendar.current.isDateInToday($0.updatedAt) && $0.updatedAt >= sevenDaysAgo
        }
    }

    private var olderNotes: [LocalNoteItem] {
        let unpinned = scope == .recentlyDeleted ? filteredNotes : filteredNotes.filter { !$0.isPinned }
        let sevenDaysAgo = Date().addingTimeInterval(-86400 * 7)
        return unpinned.filter {
            !Calendar.current.isDateInToday($0.updatedAt) && $0.updatedAt < sevenDaysAgo
        }
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            Group {
                if filteredNotes.isEmpty {
                    VStack(spacing: 12) {
                        Spacer()
                        Image(systemName: scope == .recentlyDeleted ? "trash" : "note.text")
                            .font(.system(size: 42, weight: .light))
                            .foregroundColor(.secondary.opacity(0.45))
                        Text(scope == .recentlyDeleted ? "Aucune note supprimée" : "Aucune note")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundColor(.secondary)
                        if scope != .recentlyDeleted {
                            Text("Touchez le bouton en bas à droite pour écrire une nouvelle note locale.")
                                .font(.system(size: 13.5))
                                .foregroundColor(.secondary.opacity(0.8))
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 42)
                        }
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(UIColor.systemGroupedBackground))
                } else {
                    List {
                        if !pinnedNotes.isEmpty {
                            notesSection(header: "Épinglées", icon: "pin.fill", items: pinnedNotes)
                        }
                        if !todayNotes.isEmpty {
                            notesSection(header: "Aujourd'hui", icon: nil, items: todayNotes)
                        }
                        if !recentWeekNotes.isEmpty {
                            notesSection(header: "7 derniers jours", icon: nil, items: recentWeekNotes)
                        }
                        if !olderNotes.isEmpty {
                            notesSection(header: "Plus ancien", icon: nil, items: olderNotes)
                        }
                    }
                    .listStyle(.insetGrouped)
                    .padding(.bottom, 44)
                }
            }

            // Hidden NavigationLink for Newly Created Note
            NavigationLink(
                isActive: Binding(
                    get: { selectedNoteIDForPush != nil },
                    set: { active in
                        if !active {
                            if let nid = selectedNoteIDForPush {
                                store.removeIfEmpty(id: nid)
                            }
                            selectedNoteIDForPush = nil
                        }
                    }
                ),
                destination: {
                    if let nid = selectedNoteIDForPush {
                        LocalNoteEditorView(noteID: nid, onDismissEditor: {
                            selectedNoteIDForPush = nil
                        })
                    } else {
                        EmptyView()
                    }
                },
                label: { EmptyView() }
            )
            .hidden()

            // Bottom Apple Notes Status & Compose Bar
            HStack {
                if scope == .recentlyDeleted && !filteredNotes.isEmpty {
                    Button("Tout supprimer", role: .destructive) {
                        store.emptyTrash()
                    }
                    .font(.system(size: 14, weight: .medium))
                } else {
                    Color.clear.frame(width: 28, height: 28)
                }

                Spacer()

                Text("\(filteredNotes.count) note\(filteredNotes.count > 1 ? "s" : "")")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                    .onLongPressGesture(minimumDuration: 1.1) {
                        onSecretHeaderHold()
                    }

                Spacer()

                if scope != .recentlyDeleted {
                    Button {
                        let targetFolder: UUID
                        if case .folder(let fid) = scope {
                            targetFolder = fid
                        } else {
                            targetFolder = LocalNoteFolder.defaultNotesFolderID
                        }
                        let newNote = store.createNote(in: targetFolder)
                        selectedNoteIDForPush = newNote.id
                    } label: {
                        Image(systemName: "square.and.pencil")
                            .font(.system(size: 20, weight: .regular))
                            .foregroundColor(appleNotesAccent)
                    }
                } else {
                    Color.clear.frame(width: 28, height: 28)
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 12)
            .background(.ultraThinMaterial)
            .overlay(alignment: .top) {
                Divider().opacity(0.45)
            }
        }
        .navigationTitle(title)
        .searchable(text: $searchText, prompt: "Rechercher")
        .onChange(of: searchText) { newValue in
            if security.checkSecretUnlockFromNotesSearch(newValue) {
                searchText = ""
            }
        }
        .confirmationDialog("Déplacer la note vers…", isPresented: $showMoveFolderDialog, titleVisibility: .visible) {
            ForEach(store.folders) { folder in
                Button(folder.name) {
                    if let nid = moveTargetNoteID {
                        store.moveNote(id: nid, toFolder: folder.id)
                    }
                }
            }
            Button("Annuler", role: .cancel) {}
        }
    }

    @ViewBuilder
    private func notesSection(header: String, icon: String?, items: [LocalNoteItem]) -> some View {
        Section {
            ForEach(items) { note in
                NavigationLink {
                    LocalNoteEditorView(noteID: note.id, onDismissEditor: {})
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(note.displayTitle)
                            .font(.system(size: 16.5, weight: .semibold))
                            .foregroundColor(.primary)
                            .lineLimit(1)

                        HStack(spacing: 6) {
                            Text(Self.shortDateLabel(for: note.updatedAt))
                                .font(.system(size: 14))
                                .foregroundColor(.secondary)
                            Text(note.previewSubtitle)
                                .font(.system(size: 14))
                                .foregroundColor(.secondary.opacity(0.8))
                                .lineLimit(1)
                        }

                        if scope == .allNotes,
                           let folder = store.folders.first(where: { $0.id == note.folderID }) {
                            HStack(spacing: 4) {
                                Image(systemName: "folder")
                                    .font(.system(size: 11))
                                Text(folder.name)
                                    .font(.system(size: 12))
                            }
                            .foregroundColor(.secondary.opacity(0.75))
                            .padding(.top, 1)
                        }
                    }
                    .padding(.vertical, 3)
                }
                .swipeActions(edge: .leading, allowsFullSwipe: true) {
                    if scope == .recentlyDeleted {
                        Button {
                            store.restoreNote(id: note.id)
                        } label: {
                            Label("Récupérer", systemImage: "folder.badge.plus")
                        }
                        .tint(.indigo)
                    } else {
                        Button {
                            store.togglePin(id: note.id)
                        } label: {
                            Label(note.isPinned ? "Désépingler" : "Épingler", systemImage: note.isPinned ? "pin.slash.fill" : "pin.fill")
                        }
                        .tint(.orange)
                    }
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    if scope == .recentlyDeleted {
                        Button(role: .destructive) {
                            store.permanentlyDeleteNote(id: note.id)
                        } label: {
                            Label("Supprimer", systemImage: "trash.fill")
                        }
                    } else {
                        Button(role: .destructive) {
                            store.softDeleteNote(id: note.id)
                        } label: {
                            Label("Supprimer", systemImage: "trash.fill")
                        }
                        if store.folders.count > 1 {
                            Button {
                                moveTargetNoteID = note.id
                                showMoveFolderDialog = true
                            } label: {
                                Label("Déplacer", systemImage: "folder")
                            }
                            .tint(.blue)
                        }
                    }
                }
            }
        } header: {
            HStack(spacing: 5) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(appleNotesAccent)
                }
                Text(header)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(.primary)
                    .textCase(nil)
            }
            .padding(.bottom, 2)
        }
    }

    private static func shortDateLabel(for date: Date) -> String {
        let cal = Calendar.current
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "fr_FR")
        if cal.isDateInToday(date) {
            fmt.dateFormat = "HH:mm"
            return fmt.string(from: date)
        } else if cal.isDateInYesterday(date) {
            return "Hier"
        } else {
            fmt.dateFormat = "dd/MM/yyyy"
            return fmt.string(from: date)
        }
    }
}

// MARK: - Rich Local Apple Note Editor

struct LocalNoteEditorView: View {
    @ObservedObject var store = LocalNotesStore.shared
    @ObservedObject var security = NotesSecurityManager.shared
    @Environment(\.dismiss) private var dismiss

    let noteID: UUID
    var onDismissEditor: () -> Void

    @State private var draftText: String = ""
    @State private var didLoad = false
    @FocusState private var isFocused: Bool

    private var currentNote: LocalNoteItem? {
        store.notes.first(where: { $0.id == noteID })
    }

    var body: some View {
        VStack(spacing: 0) {
            if let note = currentNote {
                Text(Self.fullTimestamp(for: note.updatedAt))
                    .font(.system(size: 12.5, weight: .regular))
                    .foregroundColor(.secondary)
                    .padding(.top, 6)
                    .padding(.bottom, 4)
            }

            // Quick interactive checklist strip if note contains checkboxes
            if draftText.contains("☐ ") || draftText.contains("☑ ") {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Button {
                            toggleNextUncheckedItem()
                        } label: {
                            Label("Cocher élément suivant", systemImage: "checkmark.circle.fill")
                                .font(.system(size: 12.5, weight: .medium))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(appleNotesAccent.opacity(0.14), in: Capsule())
                                .foregroundColor(appleNotesAccent)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 4)
                }
            }

            TextEditor(text: $draftText)
                .focused($isFocused)
                .font(.system(size: 17, weight: .regular))
                .padding(.horizontal, 14)
                .onChange(of: draftText) { newValue in
                    // Check stealth unlock `<passcode>=`
                    if let stripped = security.checkAndStripSecretTokenInNote(newValue) {
                        draftText = stripped
                        store.updateNoteContent(id: noteID, newContent: stripped)
                        return
                    }
                    store.updateNoteContent(id: noteID, newContent: newValue)
                }

            // Apple Notes Formatting Bar
            HStack(spacing: 24) {
                Button {
                    appendFormattingPrefix("☐ ")
                } label: {
                    Image(systemName: "checklist")
                        .font(.system(size: 19))
                }

                Button {
                    appendFormattingPrefix("• ")
                } label: {
                    Image(systemName: "list.bullet")
                        .font(.system(size: 19))
                }

                Button {
                    let stamp = DateFormatter.localizedString(from: Date(), dateStyle: .short, timeStyle: .short)
                    if draftText.isEmpty || draftText.hasSuffix("\n") {
                        draftText += stamp + " "
                    } else {
                        draftText += "\n" + stamp + " "
                    }
                } label: {
                    Image(systemName: "clock")
                        .font(.system(size: 18))
                }

                Spacer()

                Text("\(wordCount) mot\(wordCount > 1 ? "s" : "")")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)

                Spacer()

                Button {
                    let created = store.createNote(in: currentNote?.folderID)
                    draftText = created.content
                } label: {
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 19))
                }
            }
            .foregroundColor(appleNotesAccent)
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .background(.ultraThinMaterial)
            .overlay(alignment: .top) {
                Divider().opacity(0.45)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: 14) {
                    if let note = currentNote {
                        Menu {
                            Button {
                                store.togglePin(id: note.id)
                            } label: {
                                Label(note.isPinned ? "Désépingler" : "Épingler la note", systemImage: note.isPinned ? "pin.slash" : "pin")
                            }

                            Button {
                                UIPasteboard.general.string = draftText
                            } label: {
                                Label("Copier le texte", systemImage: "doc.on.doc")
                            }

                            Button(role: .destructive) {
                                store.softDeleteNote(id: note.id)
                                onDismissEditor()
                                dismiss()
                            } label: {
                                Label("Supprimer la note", systemImage: "trash")
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                                .font(.system(size: 18))
                        }
                    }

                    if isFocused {
                        Button("OK") {
                            isFocused = false
                        }
                        .font(.system(size: 16.5, weight: .semibold))
                    }
                }
            }
        }
        .onAppear {
            if !didLoad {
                didLoad = true
                draftText = currentNote?.content ?? ""
                if draftText.isEmpty {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        isFocused = true
                    }
                }
            }
        }
        .onDisappear {
            store.removeIfEmpty(id: noteID)
        }
    }

    private var wordCount: Int {
        draftText.split { $0.isWhitespace || $0.isNewline }.count
    }

    private func appendFormattingPrefix(_ prefix: String) {
        if draftText.isEmpty || draftText.hasSuffix("\n") {
            draftText += prefix
        } else {
            draftText += "\n" + prefix
        }
    }

    private func toggleNextUncheckedItem() {
        if let range = draftText.range(of: "☐ ") {
            draftText.replaceSubrange(range, with: "☑ ")
            let impact = UIImpactFeedbackGenerator(style: .light)
            impact.impactOccurred()
        } else if let range = draftText.range(of: "☑ ") {
            draftText.replaceSubrange(range, with: "☐ ")
        }
    }

    private static func fullTimestamp(for date: Date) -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "fr_FR")
        fmt.dateFormat = "d MMMM yyyy 'à' HH:mm"
        return fmt.string(from: date)
    }
}
