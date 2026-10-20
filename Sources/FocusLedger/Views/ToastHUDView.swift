import SwiftUI

struct ToastMessage: Identifiable, Equatable {
    let id = UUID()
    let icon: String
    let title: String
    let subtitle: String?
    let tint: Color

    init(icon: String, title: String, subtitle: String? = nil, tint: Color = Color.brand) {
        self.icon = icon
        self.title = title
        self.subtitle = subtitle
        self.tint = tint
    }
}

/// 顶部灵动毛玻璃悬浮提示胶囊（HUD）
struct ToastHUDView: View {
    let toast: ToastMessage?

    var body: some View {
        VStack {
            if let toast = toast {
                HStack(spacing: 10) {
                    Image(systemName: toast.icon)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(toast.tint)

                    VStack(alignment: .center, spacing: 1) {
                        Text(toast.title)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.primary)

                        if let sub = toast.subtitle, !sub.isEmpty {
                            Text(sub)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(0.12), radius: 12, x: 0, y: 5)
                .frame(maxWidth: 380)
                .padding(.top, 14)
                .transition(
                    .asymmetric(
                        insertion: .move(edge: .top).combined(with: .opacity).combined(with: .scale(scale: 0.9)),
                        removal: .move(edge: .top).combined(with: .opacity).combined(with: .scale(scale: 0.95))
                    )
                )
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
        .animation(.spring(response: 0.35, dampingFraction: 0.72), value: toast)
    }
}
