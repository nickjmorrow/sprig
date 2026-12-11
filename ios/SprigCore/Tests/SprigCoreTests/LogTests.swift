import SharedLog
import Testing
@testable import SprigCore

@Test func apiErrorLogsItsStatusButNotTheServerMessage() {
    let kind = AppLog.kind(APIError.http(status: 422, message: "couldn't load https://example.com/post"))
    #expect(kind == "APIError.http 422")
}
