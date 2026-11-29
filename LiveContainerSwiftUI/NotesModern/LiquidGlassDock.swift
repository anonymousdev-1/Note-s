//
//  LiquidGlassDock.swift
//  Note's
//
//  4-Icon Floating Dock (Apps, Sources, Tweaks, Réglages) with Apple Liquid Glass Morphing Cursor
//

import SwiftUI
import UIKit

struct NotesDockItem: Identifiable, Equatable {
    let id: LCTabIdentifier
    let title: String
    let icon: String
    let activeIcon: String
}

struct LiquidGlassDock: View {
    @Binding var selectedTab: LCTabIdentifier
    var isSecondaryLC: Bool = false

    @Environment(\.colorScheme) private var colorScheme

    @State private var dragX: CGFloat? = nil
    @State private var isInteracting: Bool = false
    @State private var velocityStretch: CGFloat = 1.0
    @State private var lastHoveredTab: LCTabIdentifier? = nil

    private var items: [NotesDockItem] {
        if isSecondaryLC {
            return [
                NotesDockItem(id: .apps, title: "Apps", icon: "square.grid.2x2", activeIcon: "square.grid.2x2.fill"),
                NotesDockItem(id: .settings, title: "Réglages", icon: "gearshape", activeIcon: "gearshape.fill")
            ]
        }
        return [
            NotesDockItem(id: .apps, title: "Apps", icon: "square.grid.2x2", activeIcon: "square.grid.2x2.fill"),
            NotesDockItem(id: .sources, title: "Sources", icon: "sparkles.rectangle.stack", activeIcon: "sparkles.rectangle.stack.fill"),
            NotesDockItem(id: .tweaks, title: "Tweaks", icon: "wrench.and.screwdriver", activeIcon: "wrench.and.screwdriver.fill"),
            NotesDockItem(id: .settings, title: "Réglages", icon: "gearshape", activeIcon: "gearshape.fill")
        ]
    }

    private var activeIndex: Int {
        items.firstIndex(where: { $0.id == selectedTab }) ?? 0
    }

    var body: some View {
        GeometryReader { geo in
            let totalWidth = geo.size.width
            let horizontalInset: CGFloat = 6
            let innerWidth = max(1, totalWidth - horizontalInset * 2)
            let count = max(1, items.count)
            let slotWidth = innerWidth / CGFloat(count)
            let cursorWidth = max(56, slotWidth - 4)
            let cursorHeight: CGFloat = 54

            let targetCenterX = horizontalInset + slotWidth * (CGFloat(activeIndex) + 0.5)
            let currentCenterX: CGFloat = {
                if let dragX {
                    let minX = horizontalInset + slotWidth * 0.5
                    let maxX = totalWidth - horizontalInset - slotWidth * 0.5
                    if dragX < minX {
                        return minX - pow(minX - dragX, 0.55)
                    } else if dragX > maxX {
                        return maxX + pow(dragX - maxX, 0.55)
                    }
                    return dragX
                }
                return targetCenterX
            }()

            ZStack {
                // Outer Floating Dock Glass Shell
                dockBackgroundShell

                // Interactive Morphing Apple Liquid Glass Cursor Droplet
                LiquidGlassCursorLens(
                    isInteracting: isInteracting,
                    colorScheme: colorScheme
                )
                .frame(width: cursorWidth, height: cursorHeight)
                .scaleEffect(
                    x: isInteracting ? 1.09 : velocityStretch,
                    y: isInteracting ? 1.11 : (2.0 - velocityStretch)
                )
                .position(x: currentCenterX, y: geo.size.height * 0.5)
                .animation(.spring(response: 0.34, dampingFraction: 0.74), value: activeIndex)
                .animation(.interactiveSpring(response: 0.18, dampingFraction: 0.80), value: dragX)
                .animation(.spring(response: 0.28, dampingFraction: 0.70), value: isInteracting)
                .animation(.spring(response: 0.30, dampingFraction: 0.65), value: velocityStretch)

                // 4 Dock Tab Items (Apps, Sources, Tweaks, Réglages)
                HStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                        let isSelected = (item.id == selectedTab)
                        let iconDistance: CGFloat = abs(currentCenterX - (horizontalInset + slotWidth * (CGFloat(idx) + 0.5)))
                        let proximity = max(0, 1.0 - (iconDistance / slotWidth))

                        VStack(spacing: 3) {
                            Image(systemName: isSelected ? item.activeIcon : item.icon)
                                .font(.system(size: 20, weight: isSelected ? .semibold : .medium))
                                .scaleEffect(1.0 + (isInteracting ? proximity * 0.12 : (isSelected ? 0.05 : 0.0)))
                                .symbolRenderingMode(.hierarchical)

                            Text(item.title)
                                .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium, design: .rounded))
                                .lineLimit(1)
                        }
                        .foregroundColor(
                            isSelected
                                ? activeTint(for: colorScheme)
                                : Color.primary.opacity(colorScheme == .dark ? 0.68 : 0.62)
                        )
                        .frame(width: slotWidth, height: geo.size.height)
                        .contentShape(Rectangle())
                    }
                }
                .padding(.horizontal, horizontalInset)
            }
            .contentShape(Capsule())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if !isInteracting {
                            isInteracting = true
                            lastHoveredTab = selectedTab
                        }
                        dragX = value.location.x

                        let clampedRelative = max(0, min(innerWidth - 0.01, value.location.x - horizontalInset))
                        let hoveredIdx = max(0, min(count - 1, Int(clampedRelative / slotWidth)))
                        let candidateTab = items[hoveredIdx].id

                        if candidateTab != selectedTab {
                            triggerMorphPulse()
                            let feedback = UISelectionFeedbackGenerator()
                            feedback.selectionChanged()
                            selectedTab = candidateTab
                            lastHoveredTab = candidateTab
                        }
                    }
                    .onEnded { value in
                        let clampedRelative = max(0, min(innerWidth - 0.01, value.location.x - horizontalInset))
                        let finalIdx = max(0, min(count - 1, Int(clampedRelative / slotWidth)))
                        let chosen = items[finalIdx].id
                        if chosen != selectedTab {
                            triggerMorphPulse()
                            let impact = UIImpactFeedbackGenerator(style: .light)
                            impact.impactOccurred()
                            selectedTab = chosen
                        } else if lastHoveredTab == chosen && abs(value.translation.width) < 6 {
                            let impact = UIImpactFeedbackGenerator(style: .soft)
                            impact.impactOccurred()
                        }
                        dragX = nil
                        isInteracting = false
                        lastHoveredTab = nil
                    }
            )
        }
        .frame(height: 66)
        .padding(.horizontal, 18)
    }

    private func activeTint(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 1.0, green: 0.66, blue: 0.16)
            : Color(red: 0.92, green: 0.46, blue: 0.02)
    }

    private func triggerMorphPulse() {
        velocityStretch = 1.13
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
            velocityStretch = 1.0
        }
    }

    @ViewBuilder
    private var dockBackgroundShell: some View {
        let baseCapsule = Capsule(style: .continuous)
        if #available(iOS 26.0, *) {
            baseCapsule
                .fill(.ultraThinMaterial)
                .glassEffect(.regular, in: .capsule)
                .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.42 : 0.12), radius: 22, x: 0, y: 10)
        } else {
            baseCapsule
                .fill(.ultraThinMaterial)
                .background(
                    baseCapsule
                        .fill(
                            colorScheme == .dark
                                ? Color.white.opacity(0.05)
                                : Color.white.opacity(0.52)
                        )
                )
                .overlay(
                    baseCapsule
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(colorScheme == .dark ? 0.36 : 0.85),
                                    Color.white.opacity(colorScheme == .dark ? 0.08 : 0.25),
                                    Color.white.opacity(colorScheme == .dark ? 0.22 : 0.65)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.9
                        )
                )
                .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.45 : 0.13), radius: 22, x: 0, y: 10)
        }
    }
}

// MARK: - Refractive Apple Liquid Glass Cursor Droplet

private struct LiquidGlassCursorLens: View {
    let isInteracting: Bool
    let colorScheme: ColorScheme

    var body: some View {
        let shape = Capsule(style: .continuous)

        ZStack {
            // Luminous Refractive Body
            shape
                .fill(
                    LinearGradient(
                        colors: colorScheme == .dark
                            ? [
                                Color.white.opacity(isInteracting ? 0.26 : 0.17),
                                Color(red: 1.0, green: 0.65, blue: 0.20).opacity(isInteracting ? 0.22 : 0.13),
                                Color.white.opacity(isInteracting ? 0.12 : 0.07)
                            ]
                            : [
                                Color.white.opacity(isInteracting ? 0.96 : 0.88),
                                Color(red: 1.0, green: 0.95, blue: 0.88).opacity(isInteracting ? 0.92 : 0.80),
                                Color.white.opacity(isInteracting ? 0.86 : 0.72)
                            ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

            // Top Curved Specular Caustic Glare
            GeometryReader { g in
                Ellipse()
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(colorScheme == .dark ? 0.45 : 0.95),
                                Color.white.opacity(0.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: g.size.width * 0.78, height: g.size.height * 0.46)
                    .position(x: g.size.width * 0.5, y: g.size.height * 0.24)
            }
            .clipShape(shape)

            // Prismatic Liquid Glass Rim Stroke
            shape
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(colorScheme == .dark ? 0.68 : 1.0),
                            Color(red: 1.0, green: 0.72, blue: 0.30).opacity(isInteracting ? 0.65 : 0.30),
                            Color(red: 0.55, green: 0.82, blue: 1.0).opacity(isInteracting ? 0.45 : 0.15),
                            Color.white.opacity(colorScheme == .dark ? 0.38 : 0.85)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: isInteracting ? 1.35 : 0.95
                )
        }
        .shadow(
            color: Color(red: 0.98, green: 0.58, blue: 0.08).opacity(isInteracting ? 0.26 : 0.10),
            radius: isInteracting ? 14 : 6,
            x: 0,
            y: isInteracting ? 5 : 2
        )
        .shadow(
            color: Color.black.opacity(colorScheme == .dark ? 0.32 : 0.08),
            radius: isInteracting ? 10 : 4,
            x: 0,
            y: 3
        )
    }
}

// MARK: - Ambient iOS 26 Home Screen Wallpaper Surface

struct NotesAmbientWallpaper: View {
    let theme: NotesWallpaperTheme
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            baseGradient
                .ignoresSafeArea()

            if theme != .pureMinimal {
                GeometryReader { geo in
                    ZStack {
                        Circle()
                            .fill(orbColor1)
                            .frame(width: geo.size.width * 0.85, height: geo.size.width * 0.85)
                            .blur(radius: 75)
                            .offset(x: -geo.size.width * 0.24, y: -geo.size.height * 0.18)

                        Circle()
                            .fill(orbColor2)
                            .frame(width: geo.size.width * 0.78, height: geo.size.width * 0.78)
                            .blur(radius: 85)
                            .offset(x: geo.size.width * 0.28, y: geo.size.height * 0.22)
                    }
                }
                .ignoresSafeArea()
            }
        }
    }

    private var baseGradient: LinearGradient {
        let dark = (colorScheme == .dark)
        switch theme {
        case .ios26Dynamic:
            return LinearGradient(
                colors: dark
                    ? [Color(red: 0.06, green: 0.07, blue: 0.11), Color(red: 0.10, green: 0.11, blue: 0.17), Color(red: 0.05, green: 0.06, blue: 0.09)]
                    : [Color(red: 0.94, green: 0.95, blue: 0.98), Color(red: 0.97, green: 0.95, blue: 0.93), Color(red: 0.92, green: 0.94, blue: 0.98)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .spatialBlue:
            return LinearGradient(
                colors: dark
                    ? [Color(red: 0.04, green: 0.09, blue: 0.18), Color(red: 0.07, green: 0.15, blue: 0.28), Color(red: 0.03, green: 0.06, blue: 0.12)]
                    : [Color(red: 0.86, green: 0.92, blue: 0.99), Color(red: 0.92, green: 0.96, blue: 1.0), Color(red: 0.83, green: 0.90, blue: 0.98)],
                startPoint: .top,
                endPoint: .bottom
            )
        case .auroraViolet:
            return LinearGradient(
                colors: dark
                    ? [Color(red: 0.10, green: 0.06, blue: 0.18), Color(red: 0.06, green: 0.12, blue: 0.20), Color(red: 0.05, green: 0.05, blue: 0.10)]
                    : [Color(red: 0.94, green: 0.91, blue: 0.99), Color(red: 0.90, green: 0.96, blue: 0.99), Color(red: 0.96, green: 0.93, blue: 0.98)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .warmSand:
            return LinearGradient(
                colors: dark
                    ? [Color(red: 0.12, green: 0.09, blue: 0.06), Color(red: 0.09, green: 0.08, blue: 0.08), Color(red: 0.06, green: 0.05, blue: 0.05)]
                    : [Color(red: 0.99, green: 0.95, blue: 0.89), Color(red: 0.97, green: 0.94, blue: 0.90), Color(red: 0.95, green: 0.92, blue: 0.88)],
                startPoint: .top,
                endPoint: .bottom
            )
        case .pureMinimal:
            return LinearGradient(
                colors: [Color(UIColor.systemGroupedBackground), Color(UIColor.systemGroupedBackground)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }

    private var orbColor1: Color {
        let dark = (colorScheme == .dark)
        switch theme {
        case .ios26Dynamic:
            return Color(red: 1.0, green: 0.62, blue: 0.15).opacity(dark ? 0.14 : 0.16)
        case .spatialBlue:
            return Color.cyan.opacity(dark ? 0.16 : 0.20)
        case .auroraViolet:
            return Color.purple.opacity(dark ? 0.22 : 0.18)
        case .warmSand:
            return Color.orange.opacity(dark ? 0.18 : 0.20)
        case .pureMinimal:
            return .clear
        }
    }

    private var orbColor2: Color {
        let dark = (colorScheme == .dark)
        switch theme {
        case .ios26Dynamic:
            return Color(red: 0.32, green: 0.62, blue: 1.0).opacity(dark ? 0.14 : 0.15)
        case .spatialBlue:
            return Color.blue.opacity(dark ? 0.20 : 0.18)
        case .auroraViolet:
            return Color.mint.opacity(dark ? 0.15 : 0.18)
        case .warmSand:
            return Color.yellow.opacity(dark ? 0.10 : 0.16)
        case .pureMinimal:
            return .clear
        }
    }
}
