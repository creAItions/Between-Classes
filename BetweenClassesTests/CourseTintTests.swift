import Foundation
import XCTest
@testable import BetweenClasses

final class CourseTintTests: XCTestCase {
    func testCustomTintKeyKeepsItsExactColorAndRejectsMalformedKeys() {
        XCTAssertEqual(CourseTint.key(for: 0x03A4FE), "custom:03A4FE")
        XCTAssertEqual(CourseTint.rgb(for: "custom:03a4fe"), 0x03A4FE)
        XCTAssertEqual(CourseTint.rgb(for: "custom:000000"), 0)
        XCTAssertEqual(CourseTint.rgb(for: "custom:FFFFFF"), 0xFFFFFF)
        XCTAssertNil(CourseTint.rgb(for: "teal"))
        XCTAssertNil(CourseTint.rgb(for: "custom:123"))
        XCTAssertNil(CourseTint.rgb(for: "custom:+12345"))
        XCTAssertNil(CourseTint.rgb(for: "custom:12345G"))
    }

    func testCustomColorsMaintainContrastInBothAppearances() {
        let colors: [UInt32] = [0x000000, 0xFFFFFF, 0xFFFF00, 0x663BFF, 0x177941, 0x12335A, 0x808080]
        let surfaces: [(color: UInt32, lighten: Bool)] = [(0xEFEADF, false), (0x302C25, true)]
        for surface in surfaces {
            for color in colors {
                for highContrast in [false, true] {
                    let result = CourseTint.readableRGB(
                        color, against: surface.color, lighten: surface.lighten, highContrast: highContrast
                    )
                    let luminances = [relativeLuminance(result), relativeLuminance(surface.color)].sorted()
                    XCTAssertGreaterThanOrEqual((luminances[1] + 0.05) / (luminances[0] + 0.05), highContrast ? 7 : 4.5)
                }
            }
        }
        XCTAssertEqual(CourseTint.readableRGB(0x12335A, against: 0xEFEADF, lighten: false, highContrast: false), 0x12335A)
    }

    private func relativeLuminance(_ color: UInt32) -> Double {
        zip([16, 8, 0], [0.2126, 0.7152, 0.0722]).reduce(0.0) { total, channel in
            let normalized = Double((color >> channel.0) & 0xFF) / 255
            let linear = normalized <= 0.04045 ? normalized / 12.92 : pow((normalized + 0.055) / 1.055, 2.4)
            return total + channel.1 * linear
        }
    }
}
