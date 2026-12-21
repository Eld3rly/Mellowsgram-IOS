import XCTest
import Postbox
@testable import TelegramCore

final class RecentInlineBotsTests: XCTestCase {
    func testDuplicatePeerKeepsHighestRating() {
        let first = PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value(101))
        let second = PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value(102))
        let third = PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value(103))

        let result = uniqueRecentlyUsedInlineBotRatings([
            (first, 0.5),
            (second, 0.8),
            (first, 1.2),
            (third, 0.3),
        ])

        XCTAssertEqual(result.map { $0.0 }, [first, second, third])
        XCTAssertEqual(result.map { $0.1 }, [1.2, 0.8, 0.3])
    }
}
