//
//  NotesProFeatures.swift
//  Note's
//
//  Note's 2.1 — Home Screen widgets, favourites Dock, adaptive grid metrics,
//  advanced security screens, storage cleaner and "Nouveautés" sheet.
//

import Combine
import Foundation
import SwiftUI
import UIKit

// MARK: - Brand Palette

enum NotesPalette {
    static let accent = Color(red: 0.98, green: 0.56, blue: 0.06)
    static let accentLight = Color(red: 1.0, green: 0.64, blue: 0.12)
    static let accentDeep = Color(red: 0.95, green: 0.44, blue: 0.02)

    static var accentGradient: LinearGradient {
        LinearGradient(colors: [accentLight, accentDeep], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

// MARK: - Liquid Glass Background (iOS 26 glass, material fallback)

struct NotesGlassBackground<S: Shape>: ViewModifier {
    let shape: S
    var interactive: Bool = false

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular.interactive(interactive), in: shape)
        } else {
            content.background(.ultraThinMaterial, in: shape)
        }
    }
}

extension View {
    func notesGlass<S: Shape>(_ shape: S, interactive: Bool = false) -> some View {
        modifier(NotesGlassBackground(shape: shape, interactive: interactive))
    }
}

// MARK: - Haptics

enum NotesHomeKeys {
    static let widgets = "NotesHome_ShowWidgets"
    static let dock = "NotesHome_ShowDock"
    static let labels = "NotesHome_ShowLabels"
    static let iconSize = "NotesHome_IconSize"
    static let haptics = "NotesHome_Haptics"
    static let dockBundles = "NotesHome_DockBundles"
}

@MainActor
enum NotesHaptics {
    static var enabled: Bool {
        UserDefaults.standard.object(forKey: NotesHomeKeys.haptics) as? Bool ?? true
    }

    static func light() {
        guard enabled else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    static func medium() {
        guard enabled else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    static func selection() {
        guard enabled else { return }
        UISelectionFeedbackGenerator().selectionChanged()
    }

    static func success() {
        guard enabled else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}

// MARK: - Home Screen Preferences

enum NotesIconSizePreset: String, CaseIterable, Identifiable {
    case compact
    case standard
    case large

    var id: String { rawValue }

    var title: String {
        switch self {
        case .compact: return "Compacte"
        case .standard: return "Standard"
        case .large: return "Grande"
        }
    }

    var scale: CGFloat {
        switch self {
        case .compact: return 0.86
        case .standard: return 1.0
        case .large: return 1.16
        }
    }
}

@MainActor
final class NotesHomePreferences: ObservableObject {
    static let shared = NotesHomePreferences()

    private static let keyWidgets = NotesHomeKeys.widgets
    private static let keyDock = NotesHomeKeys.dock
    private static let keyLabels = NotesHomeKeys.labels
    private static let keyIconSize = NotesHomeKeys.iconSize
    private static let keyHaptics = NotesHomeKeys.haptics
    private static let keyDockBundles = NotesHomeKeys.dockBundles

    @Published var showWidgets: Bool {
        didSet { UserDefaults.standard.set(showWidgets, forKey: Self.keyWidgets) }
    }
    @Published var showDock: Bool {
        didSet { UserDefaults.standard.set(showDock, forKey: Self.keyDock) }
    }
    @Published var showLabels: Bool {
        didSet { UserDefaults.standard.set(showLabels, forKey: Self.keyLabels) }
    }
    @Published var iconSize: NotesIconSizePreset {
        didSet { UserDefaults.standard.set(iconSize.rawValue, forKey: Self.keyIconSize) }
    }
    @Published var hapticsEnabled: Bool {
        didSet { UserDefaults.standard.set(hapticsEnabled, forKey: Self.keyHaptics) }
    }
    @Published private(set) var dockBundles: [String] {
        didSet { UserDefaults.standard.set(dockBundles, forKey: Self.keyDockBundles) }
    }

    private init() {
        let d = UserDefaults.standard
        self.showWidgets = d.object(forKey: Self.keyWidgets) as? Bool ?? true
        self.showDock = d.object(forKey: Self.keyDock) as? Bool ?? true
        self.showLabels = d.object(forKey: Self.keyLabels) as? Bool ?? true
        self.iconSize = NotesIconSizePreset(rawValue: d.string(forKey: Self.keyIconSize) ?? "") ?? .standard
        self.hapticsEnabled = d.object(forKey: Self.keyHaptics) as? Bool ?? true
        self.dockBundles = d.stringArray(forKey: Self.keyDockBundles) ?? []
    }

    var maxDockItems: Int {
        UIDevice.current.userInterfaceIdiom == .pad ? 8 : 4
    }

    static func dockKey(for app: LCAppModel) -> String {
        let rel = app.appInfo.relativeBundlePath ?? ""
        return rel.isEmpty ? app.bundleIdentifier : rel
    }

    func isInDock(_ app: LCAppModel) -> Bool {
        dockBundles.contains(Self.dockKey(for: app))
    }

    var isDockFull: Bool {
        dockBundles.count >= maxDockItems
    }

    func toggleDock(_ app: LCAppModel) {
        let key = Self.dockKey(for: app)
        if let idx = dockBundles.firstIndex(of: key) {
            dockBundles.remove(at: idx)
        } else if dockBundles.count < maxDockItems {
            dockBundles.append(key)
        }
        NotesHaptics.selection()
    }

    func dockApps(from apps: [LCAppModel]) -> [LCAppModel] {
        var result: [LCAppModel] = []
        for key in dockBundles {
            if let match = apps.first(where: { Self.dockKey(for: $0) == key }) {
                result.append(match)
            }
        }
        return result
    }

    func pruneDock(validApps: [LCAppModel]) {
        let valid = Set(validApps.map { Self.dockKey(for: $0) })
        let filtered = dockBundles.filter { valid.contains($0) }
        if filtered.count != dockBundles.count {
            dockBundles = filtered
        }
    }

    func resetToDefaults() {
        showWidgets = true
        showDock = true
        showLabels = true
        iconSize = .standard
        hapticsEnabled = true
    }
}

// MARK: - Adaptive Grid Metrics (iPhone SE → iPad Pro 13")

struct NotesHomeGridMetrics: Equatable {
    let columns: Int
    let rows: Int
    let iconSize: CGFloat
    let horizontalPadding: CGFloat
    let rowSpacing: CGFloat
    let labelWidth: CGFloat
    let labelFontSize: CGFloat
    let isRegularWidth: Bool

    var perPage: Int { max(1, columns * rows) }

    var gridItems: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 8), count: max(1, columns))
    }

    @MainActor
    static func make(size: CGSize, scale: CGFloat, showLabels: Bool) -> NotesHomeGridMetrics {
        let width = max(size.width, 220)
        let height = max(size.height, 200)
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        let isRegular = isPad && width >= 600

        let baseIcon: CGFloat
        if isRegular {
            baseIcon = width >= 1000 ? 80 : 74
        } else if width < 350 {
            baseIcon = 52
        } else {
            baseIcon = 62
        }
        let icon = min(max((baseIcon * scale).rounded(), 42), 100)

        let padding: CGFloat = isRegular ? 40 : (width < 350 ? 12 : 20)
        let minCell = icon + (isRegular ? 44 : 20)
        var columns = Int((width - padding * 2) / minCell)
        columns = max(4, min(columns, isRegular ? 8 : 6))

        let labelHeight: CGFloat = showLabels ? 20 : 0
        let cellHeight = icon + labelHeight + 6
        let rowSpacing: CGFloat = isRegular ? 28 : (height < 480 ? 10 : 18)
        var rows = Int((height + rowSpacing) / (cellHeight + rowSpacing))
        rows = max(1, min(rows, 7))

        let cellWidth = (width - padding * 2) / CGFloat(columns)
        return NotesHomeGridMetrics(
            columns: columns,
            rows: rows,
            iconSize: icon,
            horizontalPadding: padding,
            rowSpacing: rowSpacing,
            labelWidth: max(icon + 8, cellWidth - 6),
            labelFontSize: isRegular ? 13 : (width < 350 ? 10.5 : 11.5),
            isRegularWidth: isRegular
        )
    }
}

// MARK: - App Icon helper

struct NotesMiniAppIcon: View {
    @ObservedObject var model: LCAppModel
    let size: CGFloat
    let darkModeIcon: Bool
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let useDark = darkModeIcon && colorScheme == .dark
        let image: UIImage = model.appInfo.iconIsDarkIcon(useDark) ?? UIImage(named: "DefaultIcon") ?? UIImage()
        Image(uiImage: image)
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fill)
            .scaleEffect(1.10)
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.234, style: .continuous))
    }
}

// MARK: - Home Screen Widgets (Récents + Statut)

struct NotesHomeWidgetsRow: View {
    let recentApps: [LCAppModel]
    let totalApps: Int
    let hasCertificate: Bool
    let darkModeIcon: Bool
    let availableWidth: CGFloat
    let onLaunch: (LCAppModel) -> Void

    @Environment(\.colorScheme) private var colorScheme

    private var isNarrow: Bool { availableWidth < 360 }
    private var iconSize: CGFloat { availableWidth >= 700 ? 50 : (isNarrow ? 36 : 42) }

    var body: some View {
        HStack(spacing: 12) {
            recentsCard
            if !isNarrow {
                statusCard
                    .frame(maxWidth: availableWidth >= 700 ? 300 : 150)
            }
        }
    }

    private var recentsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 5) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(NotesPalette.accent)
                Text("RÉCENTS")
                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                    .tracking(0.8)
                    .foregroundColor(.secondary)
                Spacer(minLength: 0)
            }

            if recentApps.isEmpty {
                Text("Lancez une app : elle apparaîtra ici pour y revenir en un toucher.")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(spacing: isNarrow ? 10 : 14) {
                    ForEach(recentApps, id: \.self) { app in
                        Button {
                            NotesHaptics.light()
                            onLaunch(app)
                        } label: {
                            VStack(spacing: 4) {
                                NotesMiniAppIcon(model: app, size: iconSize, darkModeIcon: darkModeIcon)
                                Text(app.displayName)
                                    .font(.system(size: 9.5, weight: .medium))
                                    .foregroundColor(.primary)
                                    .lineLimit(1)
                                    .frame(width: iconSize + 10)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 96, alignment: .topLeading)
        .notesGlass(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.10 : 0.45), lineWidth: 0.6)
        )
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(greeting.uppercased())
                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                .tracking(0.8)
                .foregroundColor(.secondary)
                .lineLimit(1)

            Text(Self.dayFormatter.string(from: Date()).capitalized)
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .foregroundColor(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            HStack(spacing: 5) {
                Image(systemName: "square.grid.2x2.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(NotesPalette.accent)
                Text("\(totalApps) app\(totalApps > 1 ? "s" : "")")
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .foregroundColor(.secondary)
            }

            HStack(spacing: 5) {
                Circle()
                    .fill(hasCertificate ? Color.green : Color.orange)
                    .frame(width: 7, height: 7)
                Text(hasCertificate ? "Signature prête" : "Certificat requis")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 96, alignment: .topLeading)
        .notesGlass(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.10 : 0.45), lineWidth: 0.6)
        )
    }

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<12: return "Bonjour"
        case 12..<18: return "Bon après-midi"
        case 18..<23: return "Bonsoir"
        default: return "Bonne nuit"
        }
    }

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "fr_FR")
        f.dateFormat = "EEEE d MMMM"
        return f
    }()
}

// MARK: - Favourites Dock

struct NotesGlassDock: View {
    let apps: [LCAppModel]
    let iconSize: CGFloat
    let darkModeIcon: Bool
    let onLaunch: (LCAppModel) -> Void
    let onRemove: (LCAppModel) -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: max(14, iconSize * 0.32)) {
            ForEach(apps, id: \.self) { app in
                Button {
                    NotesHaptics.light()
                    onLaunch(app)
                } label: {
                    NotesMiniAppIcon(model: app, size: iconSize, darkModeIcon: darkModeIcon)
                        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.35 : 0.14), radius: 5, x: 0, y: 3)
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button {
                        onLaunch(app)
                    } label: {
                        Label("Ouvrir", systemImage: "play.fill")
                    }
                    Button(role: .destructive) {
                        onRemove(app)
                    } label: {
                        Label("Retirer du Dock", systemImage: "minus.circle")
                    }
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .notesGlass(RoundedRectangle(cornerRadius: iconSize * 0.5 + 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: iconSize * 0.5 + 12, style: .continuous)
                .strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.12 : 0.50), lineWidth: 0.7)
        )
    }
}

// MARK: - "Nouveautés" Sheet

struct NotesWhatsNewView: View {
    static let currentFeatureVersion = "2.1"
    private static let key = "NotesWhatsNew_SeenVersion"

    static var shouldPresent: Bool {
        UserDefaults.standard.string(forKey: key) != currentFeatureVersion
    }

    static func markPresented() {
        UserDefaults.standard.set(currentFeatureVersion, forKey: key)
    }

    let onClose: () -> Void

    private struct Feature: Identifiable {
        let id = UUID()
        let icon: String
        let color: Color
        let title: String
        let detail: String
    }

    private let features: [Feature] = [
        Feature(icon: "square.grid.3x3.fill", color: .orange, title: "Écran d'accueil adaptatif",
                detail: "La grille s'ajuste automatiquement de l'iPhone SE à l'iPad Pro 13\", en portrait comme en paysage."),
        Feature(icon: "dock.rectangle", color: .blue, title: "Dock de favoris",
                detail: "Épinglez vos apps préférées dans un Dock en verre liquide (appui long › Ajouter au Dock)."),
        Feature(icon: "clock.arrow.circlepath", color: .purple, title: "Widgets Récents & Statut",
                detail: "Relancez vos dernières apps et voyez l'état de la signature d'un coup d'œil."),
        Feature(icon: "arrow.down.app.fill", color: .green, title: "Mises à jour des Sources",
                detail: "Note's compare vos apps aux dépôts et propose les nouvelles versions en un toucher."),
        Feature(icon: "lock.shield.fill", color: .red, title: "Sécurité avancée",
                detail: "Journal des tentatives, délai progressif, verrouillage à la capture et masquage pendant l'enregistrement d'écran."),
        Feature(icon: "shippingbox.and.arrow.backward.fill", color: .teal, title: "Apps LiveContainer imbriquées",
                detail: "Les apps basées sur LiveContainer (comme Calculatrice) peuvent lancer leurs propres apps via Note's."),
        Feature(icon: "sparkles", color: .pink, title: "Nettoyage & stockage",
                detail: "Visualisez l'espace occupé et libérez les fichiers temporaires en un geste.")
    ]

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Nouveautés")
                            .font(.system(size: 32, weight: .heavy, design: .rounded))
                        Text("Note's \(Self.currentFeatureVersion)")
                            .font(.system(size: 17, weight: .semibold, design: .rounded))
                            .foregroundColor(NotesPalette.accent)
                    }
                    .padding(.top, 8)

                    ForEach(features) { feature in
                        HStack(alignment: .top, spacing: 14) {
                            Image(systemName: feature.icon)
                                .font(.system(size: 19, weight: .semibold))
                                .foregroundColor(.white)
                                .frame(width: 42, height: 42)
                                .background(feature.color, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(feature.title)
                                    .font(.system(size: 16, weight: .semibold))
                                Text(feature.detail)
                                    .font(.system(size: 14))
                                    .foregroundColor(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }

                    Button {
                        NotesHaptics.success()
                        onClose()
                    } label: {
                        Text("Continuer")
                            .font(.system(size: 17, weight: .semibold, design: .rounded))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(NotesPalette.accentGradient, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .padding(.top, 8)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 28)
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Fermer") { onClose() }
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }
}

// MARK: - Advanced Security Screen

struct NotesAdvancedSecurityView: View {
    @ObservedObject private var security = NotesSecurityManager.shared
    @State private var confirmClear = false

    private static let logFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "fr_FR")
        f.dateStyle = .medium
        f.timeStyle = .medium
        return f
    }()

    var body: some View {
        List {
            Section {
                Toggle(isOn: $security.hideWhenScreenCaptured) {
                    rowLabel(icon: "record.circle", color: .red, title: "Masquer pendant l'enregistrement d'écran")
                }
                .tint(NotesPalette.accent)

                Toggle(isOn: $security.lockOnScreenshot) {
                    rowLabel(icon: "camera.viewfinder", color: .indigo, title: "Verrouiller après une capture d'écran")
                }
                .tint(NotesPalette.accent)
                .disabled(!security.hasPasscodeConfigured)
            } header: {
                Text("Protection de l'écran")
            } footer: {
                Text("Le contenu de Note's est recouvert dès qu'un enregistrement, une recopie AirPlay ou un partage d'écran est détecté. Le verrouillage après capture nécessite un code secret.")
            }

            Section {
                Toggle(isOn: $security.escalatingLockoutEnabled) {
                    rowLabel(icon: "hourglass", color: .orange, title: "Délai progressif après erreurs")
                }
                .tint(NotesPalette.accent)

                Toggle(isOn: $security.intrusionJournalEnabled) {
                    rowLabel(icon: "list.bullet.rectangle.portrait.fill", color: .blue, title: "Journal des tentatives")
                }
                .tint(NotesPalette.accent)

                if let last = security.lastSuccessfulUnlock {
                    HStack {
                        rowLabel(icon: "checkmark.shield.fill", color: .green, title: "Dernier déverrouillage")
                        Spacer()
                        Text(Self.logFormatter.string(from: last))
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.trailing)
                    }
                }
            } header: {
                Text("Tentatives de déverrouillage")
            } footer: {
                Text("Après 5 codes erronés, la saisie est bloquée 30 s, puis 1, 2, 5 et 15 minutes. Si « Code erroné ouvre Notes » est actif sur le clavier principal, le leurre s'ouvre à la place pour rester discret.")
            }

            Section {
                if security.intrusionLog.isEmpty {
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark.seal.fill")
                            .foregroundColor(.green)
                        Text("Aucune tentative échouée enregistrée.")
                            .foregroundColor(.secondary)
                    }
                } else {
                    ForEach(Array(security.intrusionLog.prefix(50).enumerated()), id: \.offset) { _, date in
                        HStack(spacing: 10) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundColor(.orange)
                                .font(.system(size: 13))
                            Text(Self.logFormatter.string(from: date))
                                .font(.system(size: 14, design: .rounded))
                        }
                    }
                    Button(role: .destructive) {
                        confirmClear = true
                    } label: {
                        Label("Effacer le journal", systemImage: "trash")
                    }
                }
            } header: {
                HStack {
                    Text("Journal")
                    Spacer()
                    if !security.intrusionLog.isEmpty {
                        Text("\(security.intrusionLog.count)")
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Sécurité avancée")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Effacer le journal ?", isPresented: $confirmClear) {
            Button("Effacer", role: .destructive) { security.clearIntrusionLog() }
            Button("Annuler", role: .cancel) {}
        }
    }

    private func rowLabel(icon: String, color: Color, title: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(.white)
                .frame(width: 29, height: 29)
                .background(color, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            Text(title)
                .font(.system(size: 16))
                .foregroundColor(.primary)
        }
    }
}

// MARK: - Home Screen Customization Screen

struct NotesHomeCustomizationView: View {
    @ObservedObject private var prefs = NotesHomePreferences.shared

    var body: some View {
        List {
            Section {
                GeometryReader { geo in
                    homePreview(width: geo.size.width)
                }
                .frame(height: 150)
                .listRowInsets(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))
            }

            Section {
                Picker(selection: $prefs.iconSize) {
                    ForEach(NotesIconSizePreset.allCases) { preset in
                        Text(preset.title).tag(preset)
                    }
                } label: {
                    rowLabel(icon: "app.fill", color: .orange, title: "Taille des icônes")
                }

                Toggle(isOn: $prefs.showLabels) {
                    rowLabel(icon: "textformat", color: .gray, title: "Noms sous les icônes")
                }
                .tint(NotesPalette.accent)

                Toggle(isOn: $prefs.showWidgets) {
                    rowLabel(icon: "rectangle.3.group.fill", color: .purple, title: "Widgets Récents & Statut")
                }
                .tint(NotesPalette.accent)

                Toggle(isOn: $prefs.showDock) {
                    rowLabel(icon: "dock.rectangle", color: .blue, title: "Dock de favoris")
                }
                .tint(NotesPalette.accent)

                Toggle(isOn: $prefs.hapticsEnabled) {
                    rowLabel(icon: "waveform", color: .pink, title: "Retours haptiques")
                }
                .tint(NotesPalette.accent)
            } header: {
                Text("Écran d'accueil")
            } footer: {
                Text("Ajoutez une app au Dock par un appui long sur son icône › « Ajouter au Dock » (jusqu'à \(prefs.maxDockItems) apps).")
            }

            Section {
                Button(role: .destructive) {
                    prefs.resetToDefaults()
                } label: {
                    Label("Réinitialiser l'écran d'accueil", systemImage: "arrow.counterclockwise")
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Écran d'accueil")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func homePreview(width: CGFloat) -> some View {
        let metrics = NotesHomeGridMetrics.make(
            size: CGSize(width: UIScreen.main.bounds.width, height: 400),
            scale: prefs.iconSize.scale,
            showLabels: prefs.showLabels
        )
        let cols = metrics.columns
        let spacing: CGFloat = 8
        let tile = max(18, min(40, (width - 40 - CGFloat(cols - 1) * spacing) / CGFloat(cols) * prefs.iconSize.scale * 0.8))
        return ZStack {
            NotesAmbientWallpaper()
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            VStack(spacing: 10) {
                if prefs.showWidgets {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.primary.opacity(0.10))
                        .frame(height: 22)
                        .padding(.horizontal, 16)
                }
                HStack(spacing: spacing) {
                    ForEach(0..<cols, id: \.self) { idx in
                        VStack(spacing: 3) {
                            RoundedRectangle(cornerRadius: tile * 0.23, style: .continuous)
                                .fill(idx == 0 ? NotesPalette.accent : Color.primary.opacity(0.22))
                                .frame(width: tile, height: tile)
                            if prefs.showLabels {
                                Capsule()
                                    .fill(Color.primary.opacity(0.25))
                                    .frame(width: tile * 0.8, height: 3)
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
                if prefs.showDock {
                    Capsule()
                        .fill(Color.primary.opacity(0.12))
                        .frame(width: min(width * 0.6, 220), height: 20)
                }
            }
            .padding(.vertical, 12)
        }
    }

    private func rowLabel(icon: String, color: Color, title: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(.white)
                .frame(width: 29, height: 29)
                .background(color, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            Text(title)
                .font(.system(size: 16))
                .foregroundColor(.primary)
        }
    }
}

// MARK: - Storage Overview & Cleaner

struct NotesStorageCleanerView: View {
    private struct Bucket: Identifiable {
        let id: String
        let title: String
        let icon: String
        let color: Color
        let url: URL
        var bytes: Int64?
    }

    @State private var buckets: [Bucket] = []
    @State private var tempBytes: Int64? = nil
    @State private var isComputing = false
    @State private var cleanedMessage: String? = nil

    var body: some View {
        List {
            Section {
                if buckets.isEmpty {
                    HStack {
                        ProgressView()
                        Text("Analyse en cours…").foregroundColor(.secondary)
                    }
                } else {
                    storageBar
                        .listRowInsets(EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16))
                    ForEach(buckets) { bucket in
                        HStack(spacing: 12) {
                            Image(systemName: bucket.icon)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(.white)
                                .frame(width: 29, height: 29)
                                .background(bucket.color, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            Text(bucket.title)
                            Spacer()
                            if let bytes = bucket.bytes {
                                Text(Self.format(bytes))
                                    .foregroundColor(.secondary)
                                    .font(.system(size: 14, design: .rounded))
                            } else {
                                ProgressView()
                            }
                        }
                    }
                }
            } header: {
                Text("Espace utilisé par Note's")
            }

            Section {
                HStack {
                    Label("Fichiers temporaires", systemImage: "trash.circle.fill")
                    Spacer()
                    if let tempBytes {
                        Text(Self.format(tempBytes))
                            .foregroundColor(.secondary)
                    } else {
                        ProgressView()
                    }
                }
                Button {
                    cleanTemporaryFiles()
                } label: {
                    Label("Vider les fichiers temporaires", systemImage: "sparkles")
                }
                .disabled(isComputing)
            } header: {
                Text("Nettoyage")
            } footer: {
                Text(cleanedMessage ?? "Supprime les IPA téléchargées et extraites restées dans le dossier temporaire. Vos apps et leurs données ne sont jamais touchées.")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Nettoyage")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { refresh() }
    }

    private var storageBar: some View {
        let total = max(1, buckets.reduce(Int64(0)) { $0 + ($1.bytes ?? 0) })
        return VStack(alignment: .leading, spacing: 8) {
            Text(Self.format(total))
                .font(.system(size: 22, weight: .bold, design: .rounded))
            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(buckets) { bucket in
                        let fraction = CGFloat(Double(bucket.bytes ?? 0) / Double(total))
                        Rectangle()
                            .fill(bucket.color)
                            .frame(width: max(0, geo.size.width * fraction))
                    }
                    Spacer(minLength: 0)
                }
                .clipShape(Capsule())
            }
            .frame(height: 10)
            .background(Color.primary.opacity(0.08), in: Capsule())
        }
    }

    private func refresh() {
        guard !isComputing else { return }
        isComputing = true
        let initial: [Bucket] = [
            Bucket(id: "apps", title: "Applications", icon: "square.grid.2x2.fill", color: .orange, url: LCPath.bundlePath, bytes: nil),
            Bucket(id: "data", title: "Données des apps", icon: "folder.fill", color: .blue, url: LCPath.dataPath, bytes: nil),
            Bucket(id: "group", title: "Groupes d'apps", icon: "person.3.fill", color: .purple, url: LCPath.appGroupPath, bytes: nil),
            Bucket(id: "tweaks", title: "Tweaks", icon: "wrench.and.screwdriver.fill", color: .gray, url: LCPath.tweakPath, bytes: nil)
        ]
        if buckets.isEmpty { buckets = initial }
        let urls = initial.map { $0.url }
        let tmpURL = FileManager.default.temporaryDirectory
        DispatchQueue.global(qos: .utility).async {
            let sizes = urls.map { NotesDiskUsage.directorySize($0) }
            let tmp = NotesDiskUsage.directorySize(tmpURL)
            DispatchQueue.main.async {
                var updated = initial
                for i in updated.indices { updated[i].bytes = sizes[i] }
                buckets = updated
                tempBytes = tmp
                isComputing = false
            }
        }
    }

    private func cleanTemporaryFiles() {
        isComputing = true
        let tmpURL = FileManager.default.temporaryDirectory
        DispatchQueue.global(qos: .utility).async {
            let before = NotesDiskUsage.directorySize(tmpURL)
            let fm = FileManager.default
            if let items = try? fm.contentsOfDirectory(at: tmpURL, includingPropertiesForKeys: nil, options: []) {
                for item in items {
                    try? fm.removeItem(at: item)
                }
            }
            let after = NotesDiskUsage.directorySize(tmpURL)
            DispatchQueue.main.async {
                tempBytes = after
                isComputing = false
                cleanedMessage = "\(NotesDiskUsage.format(max(0, before - after))) libérés."
                Task { @MainActor in
                    NotesHaptics.success()
                }
            }
        }
    }

    private static func format(_ bytes: Int64) -> String {
        NotesDiskUsage.format(bytes)
    }
}

enum NotesDiskUsage {
    static func directorySize(_ url: URL) -> Int64 {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: url,
            includingPropertiesForKeys: [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .isRegularFileKey],
            options: [],
            errorHandler: { _, _ in true }
        ) else { return 0 }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            guard let values = try? fileURL.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .isRegularFileKey]),
                  values.isRegularFile == true else { continue }
            total += Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0)
        }
        return total
    }

    static func format(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

// MARK: - Version comparison (Sources updates)

enum NotesVersionCompare {
    /// Returns true when `candidate` is strictly newer than `installed` ("1.10.2" > "1.9").
    static func isNewer(_ candidate: String, than installed: String) -> Bool {
        let a = components(candidate)
        let b = components(installed)
        guard !a.isEmpty, !b.isEmpty else { return false }
        let count = max(a.count, b.count)
        for i in 0..<count {
            let x = i < a.count ? a[i] : 0
            let y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    private static func components(_ version: String) -> [Int] {
        var result: [Int] = []
        var current = ""
        for ch in version {
            if ch.isNumber {
                current.append(ch)
            } else if ch == "." || ch == "-" || ch == " " {
                if !current.isEmpty {
                    result.append(Int(current) ?? 0)
                    current = ""
                }
                if ch != "." { break }
            } else {
                if !current.isEmpty {
                    result.append(Int(current) ?? 0)
                    current = ""
                }
                break
            }
        }
        if !current.isEmpty { result.append(Int(current) ?? 0) }
        return result
    }
}
