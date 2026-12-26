import Foundation
import Testing

/// Keeps `SwiftCoordinator` usable from code that must not touch a user interface framework.
struct CoreBoundaryTests {
    @Test("the core module imports no user interface framework")
    func coreImportsNoUserInterfaceFramework() throws {
        let sourceFileURLs = try Self.coreSourceFileURLs()
        // An empty scan would prove nothing; Router.swift pins the scan to the real sources.
        try #require(sourceFileURLs.contains { $0.lastPathComponent == "Router.swift" })

        for sourceFileURL in sourceFileURLs {
            let sourceText = try String(contentsOf: sourceFileURL, encoding: .utf8)
            #expect(
                Self.importedUserInterfaceModules(in: sourceText) == [],
                "\(sourceFileURL.lastPathComponent) imports a user interface framework"
            )
        }
    }

    @Test("the scan recognizes every way to spell an import", arguments: [
        "import AppKit",
        "    import AppKit",
        "import Foundation; import AppKit",
        "@_exported import AppKit",
        "@preconcurrency public import AppKit",
        "import class AppKit.NSView",
        "import AppKit.NSView",
        "import\tAppKit // for NSView",
    ])
    func scanRecognizesImport(sourceLine: String) {
        #expect(Self.importedUserInterfaceModules(in: "import Foundation\n\(sourceLine)\n") == ["AppKit"])
    }

    @Test("the scan ignores other modules and comments", arguments: [
        "import AppKitCoordinator",
        "import QuartzCore",
        "// import AppKit",
        "/// Needs no `import UIKit`.",
    ])
    func scanIgnores(sourceLine: String) {
        #expect(Self.importedUserInterfaceModules(in: sourceLine) == [])
    }

    private static func coreSourceFileURLs() throws -> [URL] {
        let coreDirectoryURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/SwiftCoordinator", isDirectory: true)
        let directoryEnumerator = try #require(
            FileManager.default.enumerator(at: coreDirectoryURL, includingPropertiesForKeys: nil)
        )
        return directoryEnumerator
            .compactMap { $0 as? URL }
            .filter { $0.pathExtension == "swift" }
    }

    /// The user interface frameworks `sourceText` imports, one entry per import. Line
    /// comments are skipped.
    private static func importedUserInterfaceModules(in sourceText: String) -> [String] {
        let userInterfaceModules: Set<String> = ["AppKit", "UIKit", "Cocoa", "SwiftUI"]
        // `import class AppKit.NSView` names the kind of declaration before the module.
        let declarationKinds: Set<String> = ["typealias", "struct", "class", "enum", "protocol", "let", "var", "func"]
        let statements = sourceText
            .split(whereSeparator: \.isNewline)
            .flatMap { $0.components(separatedBy: "//")[0].split(separator: ";") }

        return statements.compactMap { statement -> String? in
            let words = statement
                .split { !($0.isLetter || $0.isNumber || $0 == "_") }
                .map(String.init)
            guard let importIndex = words.firstIndex(of: "import") else { return nil }
            let importedModule = words[(importIndex + 1)...].first { !declarationKinds.contains($0) }
            return importedModule.flatMap { userInterfaceModules.contains($0) ? $0 : nil }
        }
    }
}
