import AppKit
import SwiftUI

/// 高性能 Metal 加速纯 SwiftUI 五彩纸屑庆祝粒子系统
struct ConfettiView: View {
    @Binding var trigger: Int
    @State private var isEmitting = false
    @State private var particles: [ConfettiParticle] = []
    @State private var startTime: Date? = nil

    private let colors: [Color] = [
        Color(hex: "#0C67EA"), // 品牌蓝
        Color(hex: "#FF453A"), // 烈焰红
        Color(hex: "#FF9F0A"), // 活力橙
        Color(hex: "#FFD60A"), // 亮金黄
        Color(hex: "#30D158"), // 翡翠绿
        Color(hex: "#BF5AF2"), // 梦幻紫
        Color(hex: "#1DBCFD"), // 极光青
        Color(hex: "#FF375F")  // 珊瑚粉
    ]

    var body: some View {
        Group {
            if isEmitting {
                TimelineView(.animation) { timeline in
                    Canvas { context, size in
                        guard let start = startTime else { return }
                        let elapsed = timeline.date.timeIntervalSince(start)
                        guard elapsed < 3.8 else { return }

                        for particle in particles {
                            let t = elapsed
                            // 物理抛物线计算：初始向上冲量 + 重力下坠 + 空气阻力
                            let drag = pow(0.96, t * 60)
                            let currentX = particle.startX + particle.vx * t * drag
                            let currentY = particle.startY + particle.vy * t * drag + 0.5 * 620 * t * t
                            let currentRotation = particle.rotation + particle.vRot * t

                            // 后半程平滑淡出
                            let alpha = max(0, min(1.0, (3.8 - t) / 1.0))

                            guard currentY < size.height + 60 && currentX > -60 && currentX < size.width + 60 else {
                                continue
                            }

                            var particleContext = context
                            particleContext.opacity = alpha
                            particleContext.translateBy(x: currentX, y: currentY)
                            particleContext.rotate(by: Angle(degrees: currentRotation))

                            let rect = CGRect(
                                x: -particle.size.width / 2,
                                y: -particle.size.height / 2,
                                width: particle.size.width,
                                height: particle.size.height
                            )

                            switch particle.shape {
                            case .rectangle:
                                particleContext.fill(
                                    Path(roundedRect: rect, cornerRadius: 1.5),
                                    with: .color(particle.color)
                                )
                            case .circle:
                                particleContext.fill(
                                    Path(ellipseIn: rect),
                                    with: .color(particle.color)
                                )
                            case .ribbon:
                                // 细长彩带，随时间产生微波形翻转视觉
                                let flipScale = abs(cos(t * particle.flipSpeed))
                                var flipContext = particleContext
                                flipContext.scaleBy(x: 1.0, y: max(0.15, flipScale))
                                flipContext.fill(
                                    Path(roundedRect: rect, cornerRadius: 1),
                                    with: .color(particle.color)
                                )
                            }
                        }
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
        .onChange(of: trigger) { _, newTrigger in
            if newTrigger > 0 {
                launchCannon()
            }
        }
    }

    private func launchCannon() {
        // 触觉反馈
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)

        startTime = Date()
        isEmitting = true
        var newParticles: [ConfettiParticle] = []

        // 在窗口中上部左右双侧爆发喷射
        let baseCount = 75
        for i in 0..<baseCount {
            let color = colors[i % colors.count]
            let shapeKind: ConfettiShape = (i % 3 == 0) ? .ribbon : (i % 3 == 1 ? .rectangle : .circle)

            // 发射源：屏幕顶部中央偏下
            let startX = 470.0 + Double.random(in: -90...90)
            let startY = 160.0 + Double.random(in: -20...30)

            // 爆发角度分布：向上向四周放射
            let angle = Double.random(in: -Double.pi * 0.95 ... -Double.pi * 0.05)
            let speed = Double.random(in: 260...680)

            let vx = cos(angle) * speed
            let vy = sin(angle) * speed

            let width: Double
            let height: Double
            switch shapeKind {
            case .ribbon:
                width = Double.random(in: 10...18)
                height = Double.random(in: 4...6)
            case .rectangle:
                width = Double.random(in: 7...12)
                height = Double.random(in: 7...12)
            case .circle:
                let d = Double.random(in: 6...11)
                width = d
                height = d
            }

            newParticles.append(
                ConfettiParticle(
                    startX: startX,
                    startY: startY,
                    vx: vx,
                    vy: vy,
                    rotation: Double.random(in: 0...360),
                    vRot: Double.random(in: -380...380),
                    flipSpeed: Double.random(in: 4...12),
                    color: color,
                    size: CGSize(width: width, height: height),
                    shape: shapeKind
                )
            )
        }

        particles = newParticles

        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_800_000_000)
            isEmitting = false
            particles = []
            startTime = nil
        }
    }
}

private enum ConfettiShape {
    case rectangle
    case circle
    case ribbon
}

private struct ConfettiParticle: Identifiable {
    let id = UUID()
    let startX: Double
    let startY: Double
    let vx: Double
    let vy: Double
    let rotation: Double
    let vRot: Double
    let flipSpeed: Double
    let color: Color
    let size: CGSize
    let shape: ConfettiShape
}
