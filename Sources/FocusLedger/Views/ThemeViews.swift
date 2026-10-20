import AppKit
import SwiftUI

enum LedgerPageStyle {
    static let horizontalPadding: CGFloat = 24
    static let topPadding: CGFloat = 8
    static let bottomPadding: CGFloat = 24
    static let sectionTitle = Font.system(.title3, design: .rounded, weight: .bold)
}

public enum AppTheme: String, CaseIterable, Identifiable {
    case system = "system"
    case light = "light"
    case dark = "dark"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色模式"
        case .dark: return "深色模式"
        }
    }

    public var shortTitle: String {
        switch self {
        case .system: return "自动"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }

    public var icon: String {
        switch self {
        case .system: return "circle.righthalf.filled"
        case .light: return "sun.max.fill"
        case .dark: return "moon.fill"
        }
    }

    public var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    public var nsAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

/// 侧边栏底部的三段式主题切换药丸
struct SidebarFooterThemeView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 8) {
            Divider()
            HStack(spacing: 2) {
                ForEach(AppTheme.allCases) { theme in
                    let isSelected = model.theme == theme
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            model.theme = theme
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: theme.icon)
                                .font(.system(size: 11, weight: .medium))
                            Text(theme.shortTitle)
                                .font(.system(size: 11, weight: .medium))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(
                            isSelected ? Color.accentColor.opacity(0.15) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 6)
                        )
                        .overlay {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 6)
                                    .strokeBorder(Color.accentColor.opacity(0.3), lineWidth: 0.5)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                    .help(theme.title)
                }
            }
            .padding(3)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
        }
    }
}

/// 窗口工具栏的主题菜单按钮
struct ThemeToolbarMenu: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Menu {
            Picker("外观主题", selection: $model.theme) {
                ForEach(AppTheme.allCases) { theme in
                    Label(theme.title, systemImage: theme.icon)
                        .tag(theme)
                }
            }
            .pickerStyle(.inline)
        } label: {
            Image(systemName: model.theme.icon)
                .symbolRenderingMode(.hierarchical)
        }
        .help("外观主题：\(model.theme.title)")
    }
}
