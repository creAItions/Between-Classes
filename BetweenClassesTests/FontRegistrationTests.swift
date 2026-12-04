import UIKit
import XCTest

final class FontRegistrationTests: XCTestCase {
    @MainActor
    func testPlannerFontsAndLicensesAreBundledAndRegistered() async throws {
        let families = [
            ("AtkinsonHyperlegibleNext", ["Regular", "SemiBold", "Bold"]),
            ("Spectral", ["Regular", "SemiBold", "Bold"]),
            ("EBGaramond", ["Regular", "SemiBold", "Bold"]),
            ("LibreCaslonText", ["Regular", "SemiBold", "Bold"]),
            ("PlayfairDisplay", ["Regular", "Bold"])
        ]
        let bundle = Bundle.main
        let declaredFiles = try XCTUnwrap(bundle.object(forInfoDictionaryKey: "UIAppFonts") as? [String])
        let expectedFiles = families.flatMap { family, weights in
            weights.map { "\(family)-\($0).ttf" }
        }
        XCTAssertEqual(Set(declaredFiles), Set(expectedFiles))

        for (family, weights) in families {
            XCTAssertNotNil(bundle.url(forResource: "OFL-\(family)", withExtension: "txt"))
            for weight in weights {
                let face = "\(family)-\(weight)"
                XCTAssertNotNil(bundle.url(forResource: face, withExtension: "ttf"), "Missing resource for \(face)")
                XCTAssertEqual(UIFont(name: face, size: 17)?.fontName, face, "Unregistered font face \(face)")
            }
        }
    }
}
