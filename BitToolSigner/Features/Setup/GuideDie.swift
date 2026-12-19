import SwiftUI
import simd

/// A small orthographic die for the guide. Opposite faces add to seven.
/// World Y points up from the table. The camera looks down at the top face.
struct GuideDie: View {
    let frame: DiceDemoFrame

    private typealias Vector = SIMD3<Double>
    private static let x = Vector(1, 0, 0)
    private static let y = Vector(0, 1, 0)
    private static let z = Vector(0, 0, 1)
    private static let sides: [(normal: Vector, value: Int)] = [
        (x, 1), (-x, 6), (y, 4), (-y, 3), (z, 2), (-z, 5)
    ]

    // From 2 to 4, then 4 to 2. There is no random or interactive result.
    private var rotation: simd_quatd {
        let p = frame.roll
        let pitch = frame.second ? 1.5 * .pi * p : .pi * (2.5 * p - 0.5)
        let yaw = (frame.second ? -0.30 : 0.30) * (1 - 2 * p)
        return simd_quatd(angle: yaw, axis: Self.y)
             * simd_quatd(angle: pitch, axis: Self.x)
             * simd_quatd(angle: (frame.second ? -1 : 1) * 2 * .pi * p, axis: Self.z)
    }

    var topFace: Int {
        let pose = rotation
        return Self.sides.max { pose.act($0.normal).y < pose.act($1.normal).y }!.value
    }

    var body: some View {
        Canvas { context, size in
            let pose = rotation
            let camera = simd_quatd(angle: 1.13, axis: Self.x)
            let view = camera * pose
            let center = size.width / 2
            let x = center + (frame.second ? 1 : -1) * 0.19 * size.width * sin(frame.roll * .pi)
            let radius = 34.0
            let support = [Self.x, Self.y, Self.z].reduce(0.0) { $0 + abs(pose.act($1).y) }
            let y = 88.0 - frame.lift * 23 - (support - 1) * 13
            for width in [164.0, 218.0] {
                let ring = CGRect(x: center - width / 2, y: 88 - width * 0.23, width: width, height: width * 0.46)
                context.stroke(Path(ellipseIn: ring), with: .color(Brand.mint.opacity(0.12)), lineWidth: 1)
            }
            context.drawLayer { shadow in
                shadow.addFilter(.blur(radius: 5 + frame.lift * 6))
                let bounds = CGRect(x: x - 37, y: 105, width: 86, height: 26)
                shadow.fill(Path(ellipseIn: bounds), with: .color(.black.opacity(0.48 - frame.lift * 0.23)))
            }

            context.translateBy(x: x, y: y)
            context.scaleBy(x: radius, y: radius)
            let visible = Self.sides.filter { view.act($0.normal).z > 0.001 }
                .sorted { view.act($0.normal).z < view.act($1.normal).z }
            for (normal, value) in visible {
                let n = view.act(normal)
                let u = abs(normal.y) > 0.5 ? Self.x : simd_cross(Self.y, normal)
                let right = view.act(u)
                let down = view.act(simd_cross(u, normal))
                let transform = CGAffineTransform(a: right.x, b: -right.y, c: down.x, d: -down.y, tx: n.x, ty: -n.y)
                let light = max(0, simd_dot(n, Vector(-0.38, 0.34, 0.86)))
                let color = Color(red: 0.62 + 0.38 * light, green: 0.79 + 0.21 * light, blue: 0.75 + 0.25 * light)
                // The rounded edge around the inset square joins neighbouring faces.
                let inset = Path(CGRect(x: -0.82, y: -0.82, width: 1.64, height: 1.64))
                    .applying(CGAffineTransform(a: right.x, b: -right.y, c: down.x, d: -down.y,
                                                tx: 0.82 * n.x, ty: -0.82 * n.y))
                context.fill(inset, with: .color(color))
                context.stroke(inset, with: .color(color), style: StrokeStyle(lineWidth: 0.36, lineJoin: .round))

                var face = context
                face.concatenate(transform)
                let square = Path(roundedRect: CGRect(x: -0.96, y: -0.96, width: 1.92, height: 1.92), cornerRadius: 0.19)
                face.fill(square, with: .linearGradient(Gradient(colors: [color, color.opacity(0.2)]),
                                                        startPoint: CGPoint(x: -1, y: -1), endPoint: CGPoint(x: 1, y: 1)))
                face.stroke(square, with: .color(.white.opacity(0.33)), lineWidth: 0.028)
                Self.drawPips(value, in: &face)
            }
        }
    }

    private static func drawPips(_ value: Int, in context: inout GraphicsContext) {
        func pip(_ x: Double, _ y: Double) {
            let bounds = CGRect(x: x - 0.166, y: y - 0.166, width: 0.332, height: 0.332)
            context.fill(Path(ellipseIn: bounds.offsetBy(dx: 0, dy: 0.035)), with: .color(.white.opacity(0.78)))
            context.fill(Path(ellipseIn: bounds), with: .color(Brand.ink))
        }
        if value % 2 == 1 { pip(0, 0) }
        if value >= 2 { pip(-0.48, -0.48); pip(0.48, 0.48) }
        if value >= 4 { pip(0.48, -0.48); pip(-0.48, 0.48) }
        if value == 6 { pip(-0.48, 0); pip(0.48, 0) }
    }
}
