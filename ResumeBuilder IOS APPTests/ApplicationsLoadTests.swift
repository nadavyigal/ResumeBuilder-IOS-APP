import XCTest
@testable import ResumeBuilder_IOS_APP

@MainActor
final class ApplicationsLoadTests: XCTestCase {
    func testLateResponseCannotReplaceNewerApplicationList() async {
        let model = ApplicationsViewModel()
        let response = AsyncStream<[ApplicationItem]>.makeStream()
        let entered = AsyncStream<Void>.makeStream()
        let firstLoad = Task {
            await model.load {
                var replies = response.stream.makeAsyncIterator()
                entered.continuation.yield(())
                return await replies.next() ?? []
            }
        }
        var requests = entered.stream.makeAsyncIterator()
        _ = await requests.next()

        await model.load { [ApplicationItem(id: "current")] }
        response.continuation.yield([ApplicationItem(id: "stale")])
        response.continuation.finish()
        await firstLoad.value

        XCTAssertEqual(model.applications.map(\.id), ["current"])
        XCTAssertFalse(model.isLoading)
    }

    func testCancelledApplicationLoadDiscardsResponse() async {
        let model = ApplicationsViewModel()
        let load = Task {
            await model.load {
                withUnsafeCurrentTask { $0?.cancel() }
                return [ApplicationItem(id: "discard")]
            }
        }
        await load.value

        XCTAssertTrue(model.applications.isEmpty)
        XCTAssertFalse(model.isLoading)
    }
}
