import AppKit

enum Clipboard {
    /// Puts the image on the general pasteboard as PNG + TIFF. `pointSize`
    /// sets the DPI so Retina captures paste at their on-screen size.
    @discardableResult
    static func copy(_ image: CGImage, pointSize: CGSize) -> Bool {
        let rep = NSBitmapImageRep(cgImage: image)
        rep.size = pointSize
        guard let png = rep.representation(using: .png, properties: [:]) else {
            NSLog("KMshot: PNG encoding failed")
            return false
        }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.declareTypes([.png, .tiff], owner: nil)
        let wrotePNG = pasteboard.setData(png, forType: .png)
        if let tiff = rep.tiffRepresentation {
            pasteboard.setData(tiff, forType: .tiff)
        }
        return wrotePNG
    }
}

extension Clipboard {
    /// Puts a file on the pasteboard the way Finder's Copy does, so it pastes
    /// as an attachment in Slack, Mail, Messages, or as a file in Finder.
    static func copyFile(_ url: URL) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([url as NSURL])
    }
}
