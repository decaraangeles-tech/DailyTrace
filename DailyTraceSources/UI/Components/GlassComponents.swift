import SwiftUI

struct FloatingFrostedCard<Content: View>: View {
    @Environment(\.appPalette) private var palette

    let cornerRadius: CGFloat
    let contentPadding: CGFloat
    let onTap: (() -> Void)?
    @ViewBuilder let content: () -> Content

    init(
        cornerRadius: CGFloat = 24,
        contentPadding: CGFloat = 20,
        onTap: (() -> Void)? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.cornerRadius = cornerRadius
        self.contentPadding = contentPadding
        self.onTap = onTap
        self.content = content
    }

    var body: some View {
        let cardBody = VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .padding(contentPadding)
        .background(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(palette.floatingSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(palette.floatingBorder, lineWidth: 0.75)
        )
        .shadow(
            color: Color.black.opacity(palette.isDark ? 0.36 : 0.10),
            radius: 12,
            x: 0,
            y: 6
        )

        if let onTap {
            Button(action: onTap) {
                cardBody
            }
            .buttonStyle(.plain)
        } else {
            cardBody
        }
    }
}

struct FloatingCircleButton<Content: View>: View {
    @Environment(\.appPalette) private var palette

    let size: CGFloat
    let backgroundOverride: Color?
    let action: () -> Void
    @ViewBuilder let content: () -> Content

    init(
        size: CGFloat = 44,
        backgroundOverride: Color? = nil,
        action: @escaping () -> Void,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.size = size
        self.backgroundOverride = backgroundOverride
        self.action = action
        self.content = content
    }

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(backgroundOverride ?? palette.floatingSurface)
                Circle()
                    .strokeBorder(palette.floatingBorder, lineWidth: 0.75)
                content()
            }
            .frame(width: size, height: size)
            .shadow(
                color: Color.black.opacity(palette.isDark ? 0.34 : 0.10),
                radius: 10,
                x: 0,
                y: 4
            )
        }
        .buttonStyle(.plain)
    }
}

struct FloatingPill<Content: View>: View {
    @Environment(\.appPalette) private var palette

    let onTap: (() -> Void)?
    @ViewBuilder let content: () -> Content

    init(
        onTap: (() -> Void)? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.onTap = onTap
        self.content = content
    }

    var body: some View {
        let pill = ZStack {
            Capsule()
                .fill(palette.floatingSurface)
            Capsule()
                .strokeBorder(palette.floatingBorder, lineWidth: 0.75)
            content()
        }
        .shadow(
            color: Color.black.opacity(palette.isDark ? 0.34 : 0.10),
            radius: 10,
            x: 0,
            y: 4
        )

        if let onTap {
            Button(action: onTap) {
                pill
            }
            .buttonStyle(.plain)
        } else {
            pill
        }
    }
}

struct MinimalGroupedCard<Content: View>: View {
    @Environment(\.appPalette) private var palette

    let cornerRadius: CGFloat
    let contentPadding: CGFloat
    @ViewBuilder let content: () -> Content

    init(
        cornerRadius: CGFloat = 22,
        contentPadding: CGFloat = 0,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.cornerRadius = cornerRadius
        self.contentPadding = contentPadding
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .padding(contentPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(palette.cardSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(palette.cardBorder, lineWidth: 0.5)
        )
    }
}
