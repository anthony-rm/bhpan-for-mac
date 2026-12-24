import AppKit
import BHPanCore
import SwiftUI

enum AppTheme {
    static let brandDeep = Color(red: 0.05, green: 0.32, blue: 0.74)
    static let brand = Color(red: 0.15, green: 0.46, blue: 0.93)
    static let brandBright = Color(red: 0.24, green: 0.62, blue: 0.98)
    static let good = Color(red: 0.13, green: 0.62, blue: 0.34)
    static let warn = Color(red: 0.90, green: 0.52, blue: 0.12)
}

struct AppBackdrop: View {
    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            LinearGradient(
                colors: [AppTheme.brand.opacity(0.10), Color.clear, AppTheme.brandBright.opacity(0.05)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            RadialGradient(
                colors: [AppTheme.brandBright.opacity(0.20), AppTheme.brandBright.opacity(0.04), .clear],
                center: UnitPoint(x: 0.14, y: 0.06),
                startRadius: 10,
                endRadius: 520
            )
            RadialGradient(
                colors: [AppTheme.brand.opacity(0.12), .clear],
                center: UnitPoint(x: 0.92, y: 0.92),
                startRadius: 20,
                endRadius: 500
            )
        }
        .ignoresSafeArea()
    }
}

struct AppIconMark: View {
    var size: CGFloat = 34

    var body: some View {
        Group {
            if let icon = NSApplication.shared.applicationIconImage {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                        .fill(LinearGradient(colors: [AppTheme.brandDeep, AppTheme.brandBright],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                    Text("北航")
                        .font(.system(size: size * 0.28, weight: .semibold))
                        .foregroundStyle(.white)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
        .shadow(color: AppTheme.brand.opacity(size > 60 ? 0.30 : 0.22), radius: max(4, size * 0.12), y: max(2, size * 0.06))
        .accessibilityHidden(true)
    }
}

struct IconTile: View {
    let systemName: String
    var tint: Color = AppTheme.brand
    var size: CGFloat = 36

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(LinearGradient(colors: [tint, tint.opacity(0.72)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
            Image(systemName: systemName)
                .font(.system(size: size * 0.44, weight: .semibold))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
        .shadow(color: tint.opacity(0.24), radius: max(3, size * 0.14), y: max(1, size * 0.06))
        .accessibilityHidden(true)
    }
}

struct PageHeader<Trailing: View>: View {
    let title: String
    let subtitle: String?
    let trailing: () -> Trailing

    init(title: String, subtitle: String? = nil, @ViewBuilder trailing: @escaping () -> Trailing) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 21, weight: .semibold))
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            Spacer(minLength: 8)
            trailing()
        }
    }
}

extension PageHeader where Trailing == EmptyView {
    init(title: String, subtitle: String? = nil) {
        self.init(title: title, subtitle: subtitle, trailing: { EmptyView() })
    }
}

struct CountBadge: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.caption.weight(.medium))
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .nativeGlassPill()
    }
}

struct StatusPill: View {
    let text: String
    var color: Color = AppTheme.good

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Text(text)
                .font(.caption.weight(.medium))
        }
        .foregroundStyle(color)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(color.opacity(0.12), in: Capsule())
    }
}

struct LoadingState: View {
    let title: String

    var body: some View {
        HStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)
            Text(title)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 30)
    }
}

struct EmptyState: View {
    let systemName: String
    let title: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: systemName)
                .font(.system(size: 24, weight: .regular))
                .foregroundStyle(.tertiary)
            Text(title)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 30)
        .padding(.horizontal, 16)
    }
}

struct StatTile: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(value)
                .font(.callout.weight(.medium))
                .monospacedDigit()
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .stroke(Color.primary.opacity(0.06), lineWidth: 1))
    }
}

struct InfoRow: View {
    let title: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title)
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(value)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
        }
        .font(.callout)
    }
}

struct QuotaBar: View {
    let fraction: Double

    var body: some View {
        GeometryReader { proxy in
            let clamped = min(max(fraction, 0), 1)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.08))
                Capsule()
                    .fill(LinearGradient(colors: [AppTheme.brandDeep, AppTheme.brandBright],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(8, proxy.size.width * clamped))
            }
        }
        .frame(height: 8)
        .animation(.easeOut(duration: 0.3), value: fraction)
        .accessibilityLabel(L10n.t("云盘空间使用", "Drive usage"))
        .accessibilityValue(Fmt.percent(fraction))
    }
}

struct StatusLine: View {
    let text: String
    var isError: Bool = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: isError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                .foregroundStyle(isError ? Color.red : AppTheme.good)
            Text(text)
                .foregroundStyle(isError ? Color.red : Color.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.callout)
    }
}
