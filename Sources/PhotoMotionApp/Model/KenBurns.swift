import CoreGraphics

enum KenBurnsEffect: String, CaseIterable, Identifiable {
    case auto
    case zoomIn
    case zoomOut
    case panLeft
    case panRight
    case fadeOnly

    var id: String { rawValue }

    var label: String {
        switch self {
        case .auto: return "自动"
        case .zoomIn: return "缓慢推近"
        case .zoomOut: return "缓慢拉远"
        case .panLeft: return "向左平移"
        case .panRight: return "向右平移"
        case .fadeOnly: return "仅淡入淡出"
        }
    }
}

/// A concrete motion for one photo: linear interpolation of scale/offset
/// from `progress == 0` to `progress == 1` over the display interval.
struct MotionSpec: Equatable {
    var startScale: CGFloat
    var endScale: CGFloat
    /// Offset as a fraction of the view size (e.g. ±0.04 = 4% of width/height).
    var startDx: CGFloat
    var startDy: CGFloat
    var endDx: CGFloat
    var endDy: CGFloat

    func scale(at progress: CGFloat) -> CGFloat {
        startScale + (endScale - startScale) * progress
    }

    func offset(at progress: CGFloat, size: CGSize) -> CGSize {
        CGSize(
            width: (startDx + (endDx - startDx) * progress) * size.width,
            height: (startDy + (endDy - startDy) * progress) * size.height
        )
    }

    static func spec(for effect: KenBurnsEffect, seed: Int) -> MotionSpec {
        let resolved: KenBurnsEffect
        switch effect {
        case .auto:
            let cycle: [KenBurnsEffect] = [.zoomIn, .panRight, .zoomOut, .panLeft]
            resolved = cycle[((seed % cycle.count) + cycle.count) % cycle.count]
        default:
            resolved = effect
        }
        switch resolved {
        case .zoomIn:
            return MotionSpec(startScale: 1.0, endScale: 1.14, startDx: 0, startDy: 0, endDx: -0.015, endDy: -0.01)
        case .zoomOut:
            return MotionSpec(startScale: 1.14, endScale: 1.0, startDx: 0.015, startDy: 0.01, endDx: 0, endDy: 0)
        case .panLeft:
            return MotionSpec(startScale: 1.12, endScale: 1.12, startDx: 0.035, startDy: -0.01, endDx: -0.035, endDy: 0.01)
        case .panRight:
            return MotionSpec(startScale: 1.12, endScale: 1.12, startDx: -0.035, startDy: 0.01, endDx: 0.035, endDy: -0.01)
        case .fadeOnly, .auto:
            return MotionSpec(startScale: 1.0, endScale: 1.0, startDx: 0, startDy: 0, endDx: 0, endDy: 0)
        }
    }
}
