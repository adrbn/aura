import Foundation
import Testing
@testable import Aura

/// The folders chosen on a server, and the qualities a setting may have been saved as.
struct LibraryChoiceTests {
    @Test("the one list every server shared goes to the server in use")
    func sharedListMoves() {
        let server = UUID()
        #expect(AppSettings.foldersByServer(shared: [1, 3], oldest: 1, current: server) == [server.uuidString: [1, 3]])
        #expect(AppSettings.foldersByServer(shared: nil, oldest: 2, current: server) == [server.uuidString: [2]])
        #expect(AppSettings.foldersByServer(shared: nil, oldest: -1, current: server).isEmpty)
        #expect(AppSettings.foldersByServer(shared: [], oldest: nil, current: server).isEmpty)
        #expect(AppSettings.foldersByServer(shared: [1], oldest: nil, current: nil).isEmpty)
    }

    @Test("qualities saved by earlier versions are still read")
    func earlierQualities() {
        #expect(StreamingQuality(rawValue: "Low (128kbps)")?.bitRate == 128)
        #expect(StreamingQuality(rawValue: "Medium (192kbps)")?.bitRate == 192)
        #expect(StreamingQuality(rawValue: "High (320kbps)")?.bitRate == 320)
        #expect(DownloadQuality(rawValue: "Medium (256kbps)")?.bitRate == 256)
        #expect(StreamingQuality.allCases.compactMap(\.bitRate) == [96, 128, 192, 256, 320])
        #expect(DownloadQuality.allCases.compactMap(\.bitRate) == [96, 128, 192, 256, 320])
    }
}
