import CoreGraphics

public enum VisionCoords {
    /// The CG frame of a text region that Vision read in a picture of a whole
    /// display. `box` is Vision's `boundingBox`: fractions of the picture, with
    /// y up from the bottom edge. `display` is the display's CG frame.
    ///
    /// The fractions hold for the display as for its picture, so neither the
    /// pixel size nor the backing scale has a part in this.
    public static func cgFrame(of box: CGRect, on display: CGRect) -> CGRect {
        CGRect(
            x: display.minX + box.minX * display.width,
            y: display.minY + (1 - box.maxY) * display.height,
            width: box.width * display.width,
            height: box.height * display.height)
    }
}
