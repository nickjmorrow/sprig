import Foundation
import Testing
@testable import SprigCore

/// The Mac keeps its database under "Application Support"; a percent-encoded path ("Application%20Support") once
/// named a folder that doesn't exist, so the app fell back to memory and lost offline changes on quit.
@Test func aStoreOnDiskOpensInAFolderWithASpaceAndKeepsItsItems() throws {
    let folder = FileManager.default.temporaryDirectory
        .appending(path: UUID().uuidString, directoryHint: .isDirectory)
        .appending(path: "Application Support", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }
    let file = folder.appending(path: "sprig.sqlite")

    try LocalStore.onDisk(at: file).upsert([makeItem(id: "a")])

    #expect(try LocalStore.onDisk(at: file).item(id: "a") != nil)
    #expect(FileManager.default.fileExists(atPath: file.path(percentEncoded: false)))
}
