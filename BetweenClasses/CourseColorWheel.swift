import SwiftUI

struct CourseColorWheel: View {
    @Binding var color: UInt32
    @State private var selection: CourseWheelColor
    @State private var dragOrigin: CGPoint?
    @GestureState private var draggingHandle = false
    @Namespace private var wheelCoordinates

    init(color: Binding<UInt32>) {
        _color = color
        _selection = State(initialValue: CourseWheelColor(rgb: color.wrappedValue))
    }

    var body: some View {
        VStack(spacing: 12) {
            wheel
            VStack(spacing: 4) {
                HStack {
                    Text("Brightness")
                    Spacer()
                    Text(selection.brightness, format: .percent.precision(.fractionLength(0)))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                .plannerFont(.subheadline)
                .accessibilityHidden(true)

                Slider(value: brightness, in: 0...1, step: 0.01) {
                    Text("Brightness")
                }
                .accessibilityValue(Text(selection.brightness, format: .percent.precision(.fractionLength(0))))
            }
        }
        .onChange(of: color) { _, value in
            let rgb = value & 0xFFFFFF
            if selection.rgb != rgb { selection = CourseWheelColor(rgb: rgb) }
        }
        .onChange(of: draggingHandle) { _, isDragging in
            if !isDragging { dragOrigin = nil }
        }
    }

    private var wheel: some View {
        GeometryReader { geometry in
            let center = CGPoint(x: geometry.size.width / 2, y: geometry.size.height / 2)
            let radius = max(0, min(center.x, center.y) - 22)
            let handlePoint = selection.point(center: center, radius: radius)

            ZStack {
                wheelFace(radius: radius)
                    .frame(width: radius * 2, height: radius * 2)
                    .position(center)

                handle
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
                    .highPriorityGesture(handleDrag(center: center, radius: radius))
                    .position(handlePoint)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .coordinateSpace(name: wheelCoordinates)
            .simultaneousGesture(SpatialTapGesture(coordinateSpace: .named(wheelCoordinates)).onEnded { tap in
                let distance = hypot(tap.location.x - center.x, tap.location.y - center.y)
                if distance <= radius { select(tap.location, center: center, radius: radius) }
            })
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: 276)
        .accessibilityRepresentation {
            VStack {
                Slider(value: hueDegrees, in: 0...359, step: 1) { Text("Hue") }
                    .accessibilityValue(Text("\(Int(selection.hue * 360)) degrees"))
                Slider(value: saturation, in: 0...1, step: 0.01) { Text("Saturation") }
                    .accessibilityValue(Text(selection.saturation, format: .percent.precision(.fractionLength(0))))
            }
        }
    }

    private func wheelFace(radius: CGFloat) -> some View {
        Canvas(colorMode: .nonLinear) { context, size in
            let circle = Path(ellipseIn: CGRect(origin: .zero, size: size))
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            context.fill(circle, with: .conicGradient(Self.spectrum, center: center, angle: .zero))
            context.fill(circle, with: .radialGradient(Self.saturationFade, center: center, startRadius: 0, endRadius: radius))
        }
        .overlay { Circle().strokeBorder(Color.primary.opacity(0.15), lineWidth: 1) }
    }

    private var handle: some View {
        Circle()
            .fill(selection.swatch)
            .overlay { Circle().strokeBorder(.white, lineWidth: 2) }
            .background { Circle().strokeBorder(Color.black.opacity(0.8), lineWidth: 1).padding(-1) }
            .frame(width: 24, height: 24)
    }

    private func handleDrag(center: CGPoint, radius: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named(wheelCoordinates))
            .updating($draggingHandle) { _, active, _ in active = true }
            .onChanged { drag in
                let origin = dragOrigin ?? selection.point(center: center, radius: radius)
                dragOrigin = origin
                let point = CGPoint(x: origin.x + drag.translation.width, y: origin.y + drag.translation.height)
                select(point, center: center, radius: radius)
            }
    }

    private func select(_ point: CGPoint, center: CGPoint, radius: CGFloat) {
        guard radius > 0 else { return }
        let x = Double(point.x - center.x)
        let y = Double(point.y - center.y)
        let distance = hypot(x, y)
        var updated = selection
        if distance > 0.5 {
            let turns = atan2(y, x) / (2 * Double.pi)
            updated.hue = turns < 0 ? turns + 1 : turns
        }
        updated.saturation = min(1, distance / Double(radius))
        setSelection(updated)
    }

    private var hueDegrees: Binding<Double> {
        Binding(get: { min(359, selection.hue * 360) }, set: { value in
            var updated = selection
            updated.hue = value / 360
            setSelection(updated)
        })
    }

    private var saturation: Binding<Double> {
        Binding(get: { selection.saturation }, set: { value in
            var updated = selection
            updated.saturation = value
            setSelection(updated)
        })
    }

    private var brightness: Binding<Double> {
        Binding(get: { selection.brightness }, set: { value in
            var updated = selection
            updated.brightness = value
            setSelection(updated)
        })
    }

    private func setSelection(_ updated: CourseWheelColor) {
        selection = updated
        let rgb = updated.rgb
        if color != rgb { color = rgb }
    }

    private static let spectrum = Gradient(colors: [
        0xFF0000, 0xFFFF00, 0x00FF00, 0x00FFFF, 0x0000FF, 0xFF00FF, 0xFF0000,
    ].map { CourseWheelColor(rgb: $0).swatch })
    private static let saturationFade = Gradient(colors: [.white, .white.opacity(0)])
}

private struct CourseWheelColor {
    var hue: Double
    var saturation: Double
    var brightness: Double

    init(rgb: UInt32) {
        let red = Double((rgb >> 16) & 0xFF) / 255
        let green = Double((rgb >> 8) & 0xFF) / 255
        let blue = Double(rgb & 0xFF) / 255
        let highest = max(red, green, blue)
        let delta = highest - min(red, green, blue)
        brightness = highest
        saturation = highest > 0 ? delta / highest : 0
        guard delta > 0 else {
            hue = 0
            return
        }
        let sector: Double
        if highest == red { sector = (green - blue) / delta }
        else if highest == green { sector = (blue - red) / delta + 2 }
        else { sector = (red - green) / delta + 4 }
        let turns = sector / 6
        hue = turns < 0 ? turns + 1 : turns
    }

    var rgb: UInt32 {
        let channels = channels
        return Self.byte(channels.red) << 16 | Self.byte(channels.green) << 8 | Self.byte(channels.blue)
    }

    var swatch: Color {
        let channels = channels
        return Color(.sRGB, red: channels.red, green: channels.green, blue: channels.blue)
    }

    func point(center: CGPoint, radius: CGFloat) -> CGPoint {
        let radians = hue * 2 * Double.pi
        let distance = CGFloat(saturation) * radius
        return CGPoint(x: center.x + CGFloat(cos(radians)) * distance, y: center.y + CGFloat(sin(radians)) * distance)
    }

    private var channels: (red: Double, green: Double, blue: Double) {
        let sector = hue.truncatingRemainder(dividingBy: 1) * 6
        let chroma = brightness * saturation
        let middle = chroma * (1 - abs(sector.truncatingRemainder(dividingBy: 2) - 1))
        let bottom = brightness - chroma
        let base: (Double, Double, Double)
        switch Int(sector) {
        case 0: base = (chroma, middle, 0)
        case 1: base = (middle, chroma, 0)
        case 2: base = (0, chroma, middle)
        case 3: base = (0, middle, chroma)
        case 4: base = (middle, 0, chroma)
        default: base = (chroma, 0, middle)
        }
        return (base.0 + bottom, base.1 + bottom, base.2 + bottom)
    }

    private static func byte(_ component: Double) -> UInt32 {
        UInt32((min(1, max(0, component)) * 255).rounded())
    }
}
