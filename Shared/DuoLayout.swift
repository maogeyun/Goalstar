import SwiftUI
import UIKit

enum DuoLayoutKind: Equatable {
    case compact
    case innerPortrait
    case innerLandscape
}

/// Runtime Duo geometry. Never hardcode the outer ~78pt sidebar; compact uses system safe areas.
struct DuoLayoutMetrics: Equatable {
    var kind: DuoLayoutKind
    var size: CGSize

    static let keepOutLength: CGFloat = 48
    static let innerMargin: CGFloat = 24
    static let compactMargin: CGFloat = 16
    static let landscapeColumnGap: CGFloat = 16
    static let emptyMaxWidth: CGFloat = 560
    static let settingsMaxWidth: CGFloat = 640
    static let createFormMaxWidth: CGFloat = 760
    static let paywallMaxWidth: CGFloat = 560
    static let lightCardMaxWidth: CGFloat = 520

    static let compactFallback = DuoLayoutMetrics(
        kind: .compact,
        size: CGSize(width: 390, height: 844)
    )

    var margin: CGFloat {
        kind == .compact ? Self.compactMargin : Self.innerMargin
    }

    var keepOut: CGFloat {
        kind == .compact ? 0 : Self.keepOutLength
    }

    /// Inner-portrait pane width: `(width - 2 * margin - 48) / 2`.
    var paneWidth: CGFloat {
        switch kind {
        case .compact:
            return max(0, size.width - 2 * margin)
        case .innerPortrait:
            return max(0, (size.width - 2 * margin - keepOut) / 2)
        case .innerLandscape:
            return max(0, (size.width - 2 * margin - Self.landscapeColumnGap) / 2)
        }
    }

    var isCompact: Bool { kind == .compact }
    var isInnerPortrait: Bool { kind == .innerPortrait }
    var isInnerLandscape: Bool { kind == .innerLandscape }
    var isInner: Bool { kind != .compact }

    var landscapeGridColumns: [GridItem] {
        if isInnerLandscape {
            return [
                GridItem(.flexible(), spacing: Self.landscapeColumnGap),
                GridItem(.flexible(), spacing: Self.landscapeColumnGap)
            ]
        }
        return [GridItem(.flexible())]
    }

    func splitWidth(leadingFraction: CGFloat, gap: CGFloat = 16) -> (CGFloat, CGFloat) {
        let inner = max(0, size.width - 2 * margin - gap)
        let leading = floor(inner * leadingFraction)
        return (leading, inner - leading)
    }

    static func resolve(
        container: CGSize,
        horizontalSizeClass: UserInterfaceSizeClass?
    ) -> DuoLayoutMetrics {
        let kind: DuoLayoutKind
        if horizontalSizeClass == .regular {
            kind = container.width > container.height ? .innerLandscape : .innerPortrait
        } else {
            kind = .compact
        }
        return DuoLayoutMetrics(kind: kind, size: container)
    }
}

private struct DuoLayoutKey: EnvironmentKey {
    static let defaultValue = DuoLayoutMetrics.compactFallback
}

extension EnvironmentValues {
    var duoLayout: DuoLayoutMetrics {
        get { self[DuoLayoutKey.self] }
        set { self[DuoLayoutKey.self] = newValue }
    }
}

struct DuoReader<Content: View>: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    var content: (DuoLayoutMetrics) -> Content

    init(@ViewBuilder content: @escaping (DuoLayoutMetrics) -> Content) {
        self.content = content
    }

    var body: some View {
        GeometryReader { geo in
            let metrics = DuoLayoutMetrics.resolve(
                container: geo.size,
                horizontalSizeClass: horizontalSizeClass
            )
            content(metrics)
                .frame(width: geo.size.width, height: geo.size.height)
                .environment(\.duoLayout, metrics)
        }
    }
}

struct DuoSplit<Leading: View, Trailing: View>: View {
    var leadingFraction: CGFloat
    var gap: CGFloat = 16
    var alignment: VerticalAlignment = .top
    var leading: Leading
    var trailing: Trailing

    @Environment(\.duoLayout) private var metrics

    init(
        leadingFraction: CGFloat,
        gap: CGFloat = 16,
        alignment: VerticalAlignment = .top,
        @ViewBuilder leading: () -> Leading,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.leadingFraction = leadingFraction
        self.gap = gap
        self.alignment = alignment
        self.leading = leading()
        self.trailing = trailing()
    }

    var body: some View {
        let widths = metrics.splitWidth(leadingFraction: leadingFraction, gap: gap)
        HStack(alignment: alignment, spacing: gap) {
            leading
                .frame(width: widths.0, alignment: .topLeading)
            trailing
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

struct DuoLandscapeEmpty<Content: View>: View {
    var metrics: DuoLayoutMetrics
    var content: Content

    init(metrics: DuoLayoutMetrics, @ViewBuilder content: () -> Content) {
        self.metrics = metrics
        self.content = content()
    }

    var body: some View {
        if metrics.isInnerLandscape {
            VStack {
                Spacer(minLength: 0)
                content
                    .frame(maxWidth: DuoLayoutMetrics.emptyMaxWidth)
                    .frame(maxWidth: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .padding(.bottom, 8)
        } else {
            content
        }
    }
}

extension View {
    func duoPagePadding(_ metrics: DuoLayoutMetrics) -> some View {
        padding(.horizontal, metrics.margin)
    }

    @ViewBuilder
    func duoLeadingSelect(_ metrics: DuoLayoutMetrics) -> some View {
        if metrics.isInnerPortrait {
            HStack(spacing: 0) {
                self.frame(maxWidth: metrics.paneWidth, alignment: .leading)
                Spacer(minLength: 0)
            }
        } else {
            self
        }
    }

    @ViewBuilder
    func duoTrailingCommit(_ metrics: DuoLayoutMetrics) -> some View {
        if metrics.isInnerPortrait {
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                self.frame(maxWidth: metrics.paneWidth, alignment: .trailing)
            }
        } else {
            self
        }
    }

    @ViewBuilder
    func duoCentered(maxWidth: CGFloat, enabled: Bool) -> some View {
        if enabled {
            self
                .frame(maxWidth: maxWidth)
                .frame(maxWidth: .infinity)
        } else {
            self
        }
    }

    func duoEmptyCard(_ metrics: DuoLayoutMetrics) -> some View {
        duoCentered(maxWidth: DuoLayoutMetrics.emptyMaxWidth, enabled: metrics.isInnerLandscape)
    }

    func duoSettingsForm(_ metrics: DuoLayoutMetrics) -> some View {
        duoCentered(maxWidth: DuoLayoutMetrics.settingsMaxWidth, enabled: metrics.isInnerLandscape)
    }

    func duoCreateForm(_ metrics: DuoLayoutMetrics) -> some View {
        duoCentered(maxWidth: DuoLayoutMetrics.createFormMaxWidth, enabled: metrics.isInnerLandscape)
    }

    func duoPaywallForm(_ metrics: DuoLayoutMetrics) -> some View {
        duoCentered(maxWidth: DuoLayoutMetrics.paywallMaxWidth, enabled: metrics.isInnerLandscape || metrics.isInnerPortrait)
    }

    func duoFABPadding(_ metrics: DuoLayoutMetrics) -> some View {
        padding(.trailing, metrics.margin)
            .padding(.bottom, metrics.margin)
    }

    /// Uses the `duoLayout` environment set by `DuoReader` (not the parent view's captured metrics).
    func duoTrailingCommit() -> some View {
        modifier(DuoTrailingCommitEnv())
    }

    func duoSheetPresentation(
        compactDetents: Set<PresentationDetent> = [.medium, .large]
    ) -> some View {
        modifier(DuoSheetPresentationModifier(compactDetents: compactDetents))
    }

    func duoCreateSheetPresentation(detent: Binding<PresentationDetent>) -> some View {
        modifier(DuoCreateSheetPresentationModifier(detent: detent))
    }

    /// Secondary settings / info sheets: keep a readable line length on the inner canvas.
    func duoSettingsConstrained() -> some View {
        modifier(DuoRegularReadableWidth(maxWidth: DuoLayoutMetrics.settingsMaxWidth))
    }

    func duoCreateFormConstrained() -> some View {
        modifier(DuoRegularReadableWidth(maxWidth: DuoLayoutMetrics.createFormMaxWidth))
    }
}

private struct DuoTrailingCommitEnv: ViewModifier {
    @Environment(\.duoLayout) private var metrics

    func body(content: Content) -> some View {
        content.duoTrailingCommit(metrics)
    }
}

private struct DuoRegularReadableWidth: ViewModifier {
    var maxWidth: CGFloat
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: horizontalSizeClass == .regular ? maxWidth : .infinity)
            .frame(maxWidth: .infinity)
    }
}

private struct DuoSheetPresentationModifier: ViewModifier {
    var compactDetents: Set<PresentationDetent>
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    func body(content: Content) -> some View {
        if horizontalSizeClass == .regular {
            if #available(iOS 18.0, *) {
                content
                    .presentationSizing(.page)
                    .presentationDetents([.large])
            } else {
                content.presentationDetents([.large])
            }
        } else {
            content.presentationDetents(compactDetents)
        }
    }
}

private struct DuoCreateSheetPresentationModifier: ViewModifier {
    @Binding var detent: PresentationDetent
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    func body(content: Content) -> some View {
        if horizontalSizeClass == .regular {
            if #available(iOS 18.0, *) {
                content
                    .presentationSizing(.page)
                    .presentationDetents([.large])
            } else {
                content.presentationDetents([.large])
            }
        } else {
            content.presentationDetents([.medium, .large], selection: $detent)
        }
    }
}

enum DuoOrientation {
    static func mask(for window: UIWindow?) -> UIInterfaceOrientationMask {
        let sizeClass = window?.traitCollection.horizontalSizeClass
            ?? window?.windowScene?.traitCollection.horizontalSizeClass
        if sizeClass == .regular {
            return [.portrait, .landscapeLeft, .landscapeRight]
        }
        return .portrait
    }

    static func apply(for window: UIWindow?) {
        guard let scene = window?.windowScene else { return }
        let mask = mask(for: window)
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
    }

    static func applyCurrent() {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? scenes.first?.windows.first
        apply(for: window)
    }
}
