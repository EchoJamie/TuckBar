import AppKit

enum BrandAssets {
    static var applicationName: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "TuckBar" }

    /// App bundles carry their own copy; SwiftPM runs use the resource bundle.
    static let logoURL: URL = {
        let url = Bundle.main.url(forResource: "AppLogo", withExtension: "png", subdirectory: "Brand")
            ?? Bundle.module.url(forResource: "AppLogo", withExtension: "png", subdirectory: "Brand")
        guard let url else { preconditionFailure("Missing bundled TuckBar logo URL") }
        return url
    }()

    static let logo: NSImage = {
        guard let image = NSImage(contentsOf: logoURL) else {
            preconditionFailure("Missing bundled TuckBar logo")
        }
        image.accessibilityDescription = L10n.t("TuckBar 收纳栏")
        return image
    }()

    static let tuckedIcon = BrandDrawing.menuSymbol(collapsed: true)
    static let expandedIcon = BrandDrawing.menuSymbol(collapsed: false)
}
