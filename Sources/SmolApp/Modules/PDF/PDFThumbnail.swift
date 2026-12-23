import AppKit
import PDFKit

extension Thumbnailer {
    /// The first page.
    static func pdf(_ url: URL, password: String?, size: CGFloat) -> NSImage? {
        guard let document = PDFDocument(url: url) else { return nil }
        if document.isLocked, let password { document.unlock(withPassword: password) }
        guard !document.isLocked, let page = document.page(at: 0) else { return nil }
        return page.thumbnail(of: NSSize(width: size, height: size), for: .cropBox)
    }
}
