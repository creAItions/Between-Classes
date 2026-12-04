import Foundation

enum CourseTint {
    static func key(for rgb: UInt32) -> String {
        "custom:" + String(format: "%06X", rgb & 0xFFFFFF)
    }

    static func rgb(for key: String) -> UInt32? {
        guard key.hasPrefix("custom:") else { return nil }
        let hex = key.dropFirst("custom:".count)
        guard hex.utf8.count == 6, hex.utf8.allSatisfy({
            (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0)
        }) else { return nil }
        return UInt32(hex, radix: 16)
    }

    static func readableRGB(_ rgb: UInt32, against surface: UInt32, lighten: Bool, highContrast: Bool) -> UInt32 {
        let surfaceLuminance = luminance(surface)
        let minimum = highContrast ? 7.0 : 4.5
        if contrast(luminance(rgb), surfaceLuminance) >= minimum { return rgb }

        let target = lighten ? 255.0 : 0.0
        var lower = 0.0
        var upper = 1.0
        var readable: UInt32 = lighten ? 0xFFFFFF : 0
        for _ in 0..<10 {
            let mix = (lower + upper) / 2
            let candidate = [16, 8, 0].reduce(UInt32.zero) { value, shift in
                let start = Double((rgb >> shift) & 0xFF)
                let channel = UInt32((start + (target - start) * mix).rounded())
                return value | (channel << shift)
            }
            if contrast(luminance(candidate), surfaceLuminance) >= minimum {
                upper = mix
                readable = candidate
            } else {
                lower = mix
            }
        }
        return readable
    }

    private static func luminance(_ rgb: UInt32) -> Double {
        func linear(_ shift: Int) -> Double {
            let channel = Double((rgb >> shift) & 0xFF) / 255
            return channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(16) + 0.7152 * linear(8) + 0.0722 * linear(0)
    }

    private static func contrast(_ left: Double, _ right: Double) -> Double {
        (max(left, right) + 0.05) / (min(left, right) + 0.05)
    }
}
