import CoreGraphics
import Testing
@testable import PerchCore

struct VisionCoordsTests {

    /// The top-left quarter of a display is the upper half of Vision's y axis.
    @Test func theYAxisTurnsOver() {
        let display = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        #expect(VisionCoords.cgFrame(of: CGRect(x: 0, y: 0.5, width: 0.5, height: 0.5), on: display)
            == CGRect(x: 0, y: 0, width: 960, height: 540))
        #expect(VisionCoords.cgFrame(of: CGRect(x: 0.25, y: 0.125, width: 0.5, height: 0.25), on: display)
            == CGRect(x: 480, y: 675, width: 960, height: 270))
    }

    @Test(arguments: [
        CGRect(x: 0, y: 0, width: 1440, height: 900),
        CGRect(x: -1920, y: -180, width: 1920, height: 1080),
    ])
    func theWholePictureIsTheDisplay(_ display: CGRect) {
        #expect(VisionCoords.cgFrame(of: CGRect(x: 0, y: 0, width: 1, height: 1), on: display) == display)
    }
}
