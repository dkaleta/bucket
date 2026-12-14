import Foundation

// Xcode places the shared resources directly in the application bundle.
extension Bundle {
    static var module: Bundle { .main }
}
