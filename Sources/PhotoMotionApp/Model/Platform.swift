import Foundation
#if os(macOS)
import AppKit
import SwiftUI
#elseif os(iOS)
import SwiftUI
import UIKit
#endif

/// Cross-platform image type (NSImage on macOS, UIImage on iOS) so the
/// shared model/loader/demo code compiles for both.
#if os(macOS)
typealias PlatformImage = NSImage
extension NSImage {
    static func fromCGImage(_ cgImage: CGImage) -> NSImage {
        NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
    }
}
#elseif os(iOS)
typealias PlatformImage = UIImage
extension UIImage {
    static func fromCGImage(_ cgImage: CGImage) -> UIImage {
        UIImage(cgImage: cgImage)
    }
}
#endif

#if os(macOS) || os(iOS)
extension Image {
    init(platformImage: PlatformImage) {
        #if os(macOS)
        self.init(nsImage: platformImage)
        #else
        self.init(uiImage: platformImage)
        #endif
    }
}
#endif
