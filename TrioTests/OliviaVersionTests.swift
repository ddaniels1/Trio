import Foundation
import Testing

@testable import Trio

@Suite("Olivia version notes") struct OliviaVersionTests {
    @Test("Each version is a plain major.minor number with notes") func releases() {
        #expect(!OliviaVersion.releases.isEmpty)
        for release in OliviaVersion.releases {
            let parts = release.version.split(separator: ".", omittingEmptySubsequences: false)
            #expect(parts.count == 2 && parts.allSatisfy { Int($0) != nil })
            #expect(!release.features.isEmpty)
        }
    }

    @Test("Versions are listed newest first, so the current one is the newest") func order() {
        let numbers = OliviaVersion.releases.map { $0.version.split(separator: ".").compactMap { Int($0) } }
        for (newer, older) in zip(numbers, numbers.dropFirst()) {
            #expect(older.lexicographicallyPrecedes(newer))
        }
        #expect(OliviaVersion.current.version == OliviaVersion.releases.first?.version)
    }
}
