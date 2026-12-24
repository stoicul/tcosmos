import AppKit
import SwiftUI

public struct CosmosBrandDot: View {
    public var size: CGFloat = 9

    public init(size: CGFloat = 9) {
        self.size = size
    }

    public var body: some View {
        Circle()
            .fill(
                RadialGradient(
                    colors: [CosmosUI.accent, CosmosBrandTheme.royalBlue],
                    center: .center,
                    startRadius: 0,
                    endRadius: size * 0.6
                )
            )
            .frame(width: size, height: size)
            .shadow(color: CosmosUI.accent.opacity(0.65), radius: 5)
    }
}

public enum CosmosTooltipPlacement: Sendable {
    case auto
    case trailing
    case bottom
    case top
}

private final class TooltipAnchorNSView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}

private struct TooltipAnchorBridge: NSViewRepresentable {
    let onView: (NSView) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = TooltipAnchorNSView()
        DispatchQueue.main.async {
            onView(view)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            onView(nsView)
        }
    }
}

@MainActor
public final class CosmosTooltipPresenter {
    public static let shared = CosmosTooltipPresenter()

    private var panel: NSPanel?
    private var pendingTask: Task<Void, Never>?
    private var activeToken: UUID?
    private var eventMonitor: Any?

    private init() {}

    public func schedule(
        _ text: String,
        token: UUID,
        anchorView: NSView?,
        placement: CosmosTooltipPlacement = .auto
    ) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        pendingTask?.cancel()
        activeToken = token

        pendingTask = Task { @MainActor [weak self, weak anchorView] in
            try? await Task.sleep(nanoseconds: 280_000_000)
            guard !Task.isCancelled, let self, self.activeToken == token else { return }
            self.showNow(trimmed, anchorView: anchorView, placement: placement)
        }
    }

    public func hide(token: UUID? = nil) {
        if let token, token != activeToken {
            return
        }
        pendingTask?.cancel()
        pendingTask = nil
        activeToken = nil
        panel?.orderOut(nil)
    }

    private func installEventMonitorIfNeeded() {
        guard eventMonitor == nil else { return }
        eventMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel, .keyDown]
        ) { [weak self] event in
            self?.hide()
            return event
        }
    }

    private func showNow(_ text: String, anchorView: NSView?, placement: CosmosTooltipPlacement) {
        guard NSApp.isActive else { return }
        installEventMonitorIfNeeded()

        let pillView = Text(text)
            .font(.system(size: 11, weight: .medium))
            .foregroundColor(CosmosUI.textPrimary)
            .multilineTextAlignment(.leading)
            .fixedSize()
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(CosmosUI.bgElevated.opacity(0.98))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(CosmosUI.borderStrong, lineWidth: 1)
            )
            .preferredColorScheme(.dark)

        let hosting = NSHostingView(rootView: pillView)
        hosting.layoutSubtreeIfNeeded()
        var size = hosting.fittingSize

        let tipPanel: NSPanel
        if let existing = panel {
            tipPanel = existing
        } else {
            let p = NSPanel(
                contentRect: NSRect(origin: .zero, size: size),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            p.isFloatingPanel = true
            p.level = .popUpMenu
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = true
            p.ignoresMouseEvents = true
            p.hidesOnDeactivate = true
            p.collectionBehavior = [.canJoinAllSpaces, .transient]
            panel = p
            tipPanel = p
        }

        // Build clean final view (wrapped only if single-line exceeds 300pt)
        let finalHosting: NSHostingView<AnyView>
        if size.width > 300 {
            let wrapped = AnyView(
                Text(text)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(CosmosUI.textPrimary)
                    .multilineTextAlignment(.leading)
                    .frame(width: 280, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(CosmosUI.bgElevated.opacity(0.98))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(CosmosUI.borderStrong, lineWidth: 1)
                    )
                    .preferredColorScheme(.dark)
            )
            finalHosting = NSHostingView(rootView: wrapped)
            finalHosting.layoutSubtreeIfNeeded()
            size = finalHosting.fittingSize
        } else {
            finalHosting = NSHostingView(rootView: AnyView(pillView))
            finalHosting.layoutSubtreeIfNeeded()
            size = finalHosting.fittingSize
        }

        tipPanel.contentView = finalHosting

        let anchorRect: NSRect
        let hostWindow: NSWindow?
        if let anchorView, let win = anchorView.window {
            let rectInWin = anchorView.convert(anchorView.bounds, to: nil)
            anchorRect = win.convertToScreen(rectInWin)
            hostWindow = win
        } else {
            let mouse = NSEvent.mouseLocation
            anchorRect = NSRect(x: mouse.x - 10, y: mouse.y - 10, width: 20, height: 20)
            hostWindow = NSApp.keyWindow ?? NSApp.mainWindow
        }

        let screenFrame = hostWindow?.screen?.visibleFrame
            ?? NSScreen.screens.first(where: { NSMouseInRect(anchorRect.origin, $0.frame, false) })?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        let resolvedPlacement: CosmosTooltipPlacement
        if placement == .auto {
            if let win = hostWindow, anchorRect.minX - win.frame.minX < 72 {
                resolvedPlacement = .trailing
            } else if anchorRect.minY - screenFrame.minY < size.height + 24 {
                resolvedPlacement = .top
            } else {
                resolvedPlacement = .bottom
            }
        } else {
            resolvedPlacement = placement
        }

        var origin: NSPoint
        switch resolvedPlacement {
        case .trailing:
            origin = NSPoint(
                x: anchorRect.maxX + 8,
                y: anchorRect.midY - size.height / 2
            )
            if origin.x + size.width > screenFrame.maxX - 8 {
                origin.x = anchorRect.minX - size.width - 8
            }
        case .top:
            origin = NSPoint(
                x: anchorRect.midX - size.width / 2,
                y: anchorRect.maxY + 6
            )
            if origin.y + size.height > screenFrame.maxY - 8 {
                origin.y = anchorRect.minY - size.height - 6
            }
        case .bottom, .auto:
            origin = NSPoint(
                x: anchorRect.midX - size.width / 2,
                y: anchorRect.minY - size.height - 6
            )
            if origin.y < screenFrame.minY + 8 {
                origin.y = anchorRect.maxY + 6
            }
        }

        origin.x = min(max(origin.x, screenFrame.minX + 8), screenFrame.maxX - size.width - 8)
        origin.y = min(max(origin.y, screenFrame.minY + 8), screenFrame.maxY - size.height - 8)

        tipPanel.setFrame(NSRect(origin: origin, size: size), display: true)
        tipPanel.orderFrontRegardless()
    }
}

private struct CosmosTooltipModifier: ViewModifier {
    let text: String
    let placement: CosmosTooltipPlacement
    @State private var token = UUID()
    @State private var anchorView: NSView?

    func body(content: Content) -> some View {
        content
            .accessibilityLabel(text)
            .background(
                TooltipAnchorBridge { view in
                    anchorView = view
                }
            )
            .onHover { hovering in
                if hovering {
                    CosmosTooltipPresenter.shared.schedule(
                        text,
                        token: token,
                        anchorView: anchorView,
                        placement: placement
                    )
                } else {
                    CosmosTooltipPresenter.shared.hide(token: token)
                }
            }
            .onDisappear {
                CosmosTooltipPresenter.shared.hide(token: token)
            }
    }
}

public extension View {
    func cosmosTooltip(_ text: String, placement: CosmosTooltipPlacement = .auto) -> some View {
        modifier(CosmosTooltipModifier(text: text, placement: placement))
    }
}

public struct CosmosIconButton: View {
    public let systemImage: String
    public let help: String
    public var size: CGFloat = 12
    public var boxSize: CGFloat = 24
    public var tint: Color = CosmosUI.textSecondary
    public var active: Bool = false
    public var tooltipPlacement: CosmosTooltipPlacement = .auto
    public let action: () -> Void

    @State private var hovered = false

    public init(
        systemImage: String,
        help: String,
        size: CGFloat = 12,
        boxSize: CGFloat = 24,
        tint: Color = CosmosUI.textSecondary,
        active: Bool = false,
        tooltipPlacement: CosmosTooltipPlacement = .auto,
        action: @escaping () -> Void
    ) {
        self.systemImage = systemImage
        self.help = help
        self.size = size
        self.boxSize = boxSize
        self.tint = tint
        self.active = active
        self.tooltipPlacement = tooltipPlacement
        self.action = action
    }

    public var body: some View {
        Button {
            CosmosTooltipPresenter.shared.hide()
            action()
        } label: {
            Image(systemName: systemImage)
                .font(.system(size: size, weight: .medium))
                .foregroundColor(active ? CosmosUI.accent : (hovered ? CosmosUI.textPrimary : tint))
                .frame(width: boxSize, height: boxSize)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(active ? CosmosUI.bgActive : (hovered ? CosmosUI.bgHover : Color.clear))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .cosmosTooltip(help, placement: tooltipPlacement)
    }
}

public struct CosmosShellBadge: View {
    public let text: String
    public var color: Color = CosmosUI.textSecondary
    public var monospaced: Bool = true
    public var maxWidth: CGFloat? = nil

    public init(
        _ text: String,
        color: Color = CosmosUI.textSecondary,
        monospaced: Bool = true,
        maxWidth: CGFloat? = nil
    ) {
        self.text = text
        self.color = color
        self.monospaced = monospaced
        self.maxWidth = maxWidth
    }

    public var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold, design: monospaced ? .monospaced : .default))
            .foregroundColor(color)
            .lineLimit(1)
            .truncationMode(.middle)
            .frame(maxWidth: maxWidth, alignment: .leading)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                RoundedRectangle(cornerRadius: 4)
                    .fill(CosmosUI.bgRoot.opacity(0.85))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .stroke(CosmosUI.borderStrong, lineWidth: 1)
            )
    }
}

public struct CosmosStatePill: View {
    public let state: SessionState

    public init(state: SessionState) {
        self.state = state
    }

    private var colors: (bg: Color, fg: Color) {
        switch state {
        case .running:
            return (CosmosUI.success.opacity(0.14), CosmosUI.success)
        case .starting, .validating, .created:
            return (CosmosUI.warning.opacity(0.16), CosmosUI.warning)
        case .failed:
            return (CosmosUI.danger.opacity(0.20), CosmosUI.danger)
        case .closing, .exited:
            return (CosmosUI.textSecondary.opacity(0.16), CosmosUI.textSecondary)
        }
    }

    public var body: some View {
        Text(state.rawValue.uppercased())
            .font(.system(size: 9.5, weight: .bold))
            .foregroundColor(colors.fg)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(colors.bg))
    }
}

public struct CosmosPrimaryButtonStyle: ButtonStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundColor(Color(hex: 0xF8FAFC))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(configuration.isPressed ? Color(hex: 0x0369A1) : CosmosUI.accentStrong)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(CosmosUI.accent.opacity(0.8), lineWidth: 1)
            )
    }
}

public struct CosmosSecondaryButtonStyle: ButtonStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundColor(CosmosUI.textPrimary)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(configuration.isPressed ? CosmosUI.bgActive : CosmosUI.bgElevated)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(CosmosUI.borderStrong, lineWidth: 1)
            )
    }
}

public struct CosmosDangerButtonStyle: ButtonStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundColor(Color(hex: 0xFECACA))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(CosmosUI.danger.opacity(configuration.isPressed ? 0.28 : 0.14))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(CosmosUI.danger.opacity(0.45), lineWidth: 1)
            )
    }
}

public struct CosmosInfoBox: View {
    public let text: String
    public var isWarning: Bool = false

    public init(_ text: String, isWarning: Bool = false) {
        self.text = text
        self.isWarning = isWarning
    }

    public var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: isWarning ? "exclamationmark.triangle.fill" : "info.circle.fill")
                .font(.system(size: 12))
                .foregroundColor(isWarning ? CosmosUI.warning : CosmosUI.accent)
                .padding(.top, 1)
            Text(text)
                .font(.system(size: 11.5))
                .foregroundColor(CosmosUI.textPrimary.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill((isWarning ? CosmosUI.warning : CosmosUI.accent).opacity(0.10))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke((isWarning ? CosmosUI.warning : CosmosUI.accent).opacity(0.30), lineWidth: 1)
        )
    }
}

public struct CosmosStatCard: View {
    public let label: String
    public let value: String
    public var valueColor: Color = CosmosUI.textPrimary

    public init(label: String, value: String, valueColor: Color = CosmosUI.textPrimary) {
        self.label = label
        self.value = value
        self.valueColor = valueColor
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label.uppercased())
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundColor(CosmosUI.textMuted)
                .tracking(0.5)
            Text(value)
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .foregroundColor(valueColor)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(CosmosUI.bgElevated))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(CosmosUI.border, lineWidth: 1))
    }
}

public struct ThemeSwatchPill: View {
    public let preset: TerminalThemePreset
    public let isSelected: Bool
    public var compact: Bool = false
    public let onSelect: () -> Void

    @State private var hovered = false

    public init(
        preset: TerminalThemePreset,
        isSelected: Bool,
        compact: Bool = false,
        onSelect: @escaping () -> Void
    ) {
        self.preset = preset
        self.isSelected = isSelected
        self.compact = compact
        self.onSelect = onSelect
    }

    public var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 7) {
                Text(">_")
                    .font(.system(size: compact ? 9 : 10, weight: .bold, design: .monospaced))
                    .foregroundColor(preset.foreground.swiftUIColor)
                    .frame(width: compact ? 22 : 26, height: compact ? 18 : 22)
                    .background(
                        RoundedRectangle(cornerRadius: 4)
                            .fill(preset.background.swiftUIColor)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 4)
                            .stroke(preset.accent.swiftUIColor, lineWidth: 1.5)
                    )

                Text(compact ? preset.shortLabel : preset.label)
                    .font(.system(size: compact ? 11 : 11.5, weight: isSelected ? .semibold : .regular))
                    .foregroundColor(isSelected ? CosmosUI.textPrimary : CosmosUI.textSecondary)
                    .lineLimit(1)

                Spacer(minLength: 0)

                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(CosmosUI.accent)
                }
            }
            .padding(.horizontal, compact ? 7 : 9)
            .padding(.vertical, compact ? 5 : 6)
            .background(
                RoundedRectangle(cornerRadius: 7)
                    .fill(isSelected ? CosmosUI.bgActive : (hovered ? CosmosUI.bgHover : CosmosUI.bgRoot.opacity(0.75)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .stroke(isSelected ? CosmosUI.accent.opacity(0.85) : CosmosUI.borderStrong, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }
}

public struct ThemeSwatchGridPicker: View {
    public let selectedThemeId: String?
    public var includeAppDefaultOption: Bool = false
    public var compact: Bool = false
    public var columnsCount: Int = 3
    public let onSelect: (String?) -> Void

    public init(
        selectedThemeId: String?,
        includeAppDefaultOption: Bool = false,
        compact: Bool = false,
        columnsCount: Int = 3,
        onSelect: @escaping (String?) -> Void
    ) {
        self.selectedThemeId = selectedThemeId
        self.includeAppDefaultOption = includeAppDefaultOption
        self.compact = compact
        self.columnsCount = columnsCount
        self.onSelect = onSelect
    }

    public var body: some View {
        let cols = Array(repeating: GridItem(.flexible(), spacing: 6), count: columnsCount)
        VStack(alignment: .leading, spacing: 8) {
            if includeAppDefaultOption {
                Button {
                    onSelect(nil)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 11))
                            .foregroundColor(CosmosUI.accent)
                        Text("Follow App Default Theme")
                            .font(.system(size: 11.5, weight: selectedThemeId == nil ? .semibold : .regular))
                            .foregroundColor(CosmosUI.textPrimary)
                        Spacer()
                        if selectedThemeId == nil {
                            Image(systemName: "checkmark")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(CosmosUI.accent)
                        }
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 7)
                            .fill(selectedThemeId == nil ? CosmosUI.bgActive : CosmosUI.bgRoot.opacity(0.75))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7)
                            .stroke(selectedThemeId == nil ? CosmosUI.accent.opacity(0.85) : CosmosUI.borderStrong, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }

            LazyVGrid(columns: cols, spacing: 6) {
                ForEach(TerminalThemePreset.allPresets) { preset in
                    ThemeSwatchPill(
                        preset: preset,
                        isSelected: selectedThemeId == preset.id,
                        compact: compact
                    ) {
                        onSelect(preset.id)
                    }
                }
            }
        }
    }
}

public struct TabActivityIconView: View {
    public let kind: TabActivityKind
    public let accentColor: Color
    public let activityLevel: Double

    public init(kind: TabActivityKind, accentColor: Color, activityLevel: Double) {
        self.kind = kind
        self.accentColor = accentColor
        self.activityLevel = activityLevel
    }

    public var body: some View {
        if kind == .idle {
            Circle()
                .fill(accentColor)
                .frame(width: 7, height: 7)
                .shadow(
                    color: activityLevel > 0.02 ? accentColor.opacity(0.85 * activityLevel) : Color.clear,
                    radius: 3 + 4 * activityLevel
                )
        } else if let badge = kind.badgeText {
            ZStack(alignment: .topTrailing) {
                Text(badge)
                    .font(.system(size: 8.5, weight: .heavy, design: .rounded))
                    .foregroundColor(kind == .python ? Color(hex: 0x0B0F17) : .white)
                    .padding(.horizontal, 3.5)
                    .padding(.vertical, 1.5)
                    .background(
                        RoundedRectangle(cornerRadius: 3.5)
                            .fill(kind.tintColor)
                    )
                    .shadow(
                        color: activityLevel > 0.02 ? kind.tintColor.opacity(0.9 * activityLevel) : Color.clear,
                        radius: 2 + 4 * activityLevel
                    )

                if kind.hasServerBadgeDot {
                    Circle()
                        .fill(CosmosUI.success)
                        .frame(width: 5, height: 5)
                        .overlay(Circle().stroke(CosmosUI.bgSurface, lineWidth: 1))
                        .offset(x: 2, y: -2)
                }
            }
        } else if let symbol = kind.sfSymbol {
            ZStack(alignment: .topTrailing) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(kind.tintColor)
                    .shadow(
                        color: activityLevel > 0.02 ? kind.tintColor.opacity(0.9 * activityLevel) : Color.clear,
                        radius: 2 + 4 * activityLevel
                    )

                if kind.hasServerBadgeDot {
                    Circle()
                        .fill(CosmosUI.success)
                        .frame(width: 4.5, height: 4.5)
                        .offset(x: 2, y: -2)
                }
            }
        }
    }
}

public struct CosmosOscProgressBar: View {
    public let progress: TerminalProgressState
    public let accentColor: Color
    public var height: CGFloat = 2.5
    public var isPaused: Bool = false

    public init(progress: TerminalProgressState, accentColor: Color, height: CGFloat = 2.5, isPaused: Bool = false) {
        self.progress = progress
        self.accentColor = accentColor
        self.height = height
        self.isPaused = isPaused
    }

    private var barColor: Color {
        switch progress.kind {
        case .error: return CosmosUI.danger
        case .paused: return CosmosUI.warning
        case .normal, .indeterminate, .hidden: return accentColor
        }
    }

    public var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(barColor.opacity(0.16))

                if progress.kind == .indeterminate {
                    TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: isPaused)) { context in
                        let period: TimeInterval = 1.35
                        let t = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period) / period
                        let segmentW = max(22, geo.size.width * 0.34)
                        let xOffset = -segmentW + (geo.size.width + segmentW) * CGFloat(t)
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [barColor.opacity(0.25), barColor, barColor.opacity(0.25)],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: segmentW, height: height)
                            .offset(x: xOffset)
                    }
                } else {
                    let pct = CGFloat(max(0, min(100, progress.percent ?? 0))) / 100.0
                    Rectangle()
                        .fill(barColor)
                        .frame(width: max(progress.percent == 0 ? 0 : 4, geo.size.width * pct), height: height)
                        .shadow(color: barColor.opacity(0.55), radius: 3)
                        .animation(.easeOut(duration: 0.16), value: progress.percent)
                }
            }
            .clipped()
        }
        .frame(height: height)
        .allowsHitTesting(false)
    }
}
