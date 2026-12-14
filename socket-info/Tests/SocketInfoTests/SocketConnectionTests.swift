import Darwin
import Foundation
import Matter
import Testing
@testable import SocketInfo

@Test func recognizesMatterNoRoute() {
    let observed = NSError(domain: MTRErrorDomain, code: 1, userInfo: ["errorCode": 33554497])
    #expect(SocketRouteError.matches(observed))
    let network = NSError(domain: NSPOSIXErrorDomain, code: Int(ENETUNREACH))
    #expect(SocketRouteError.matches(network))
    #expect(SocketRouteError.matches(NSError(domain: MTRErrorDomain, code: 1,
                                             userInfo: [NSUnderlyingErrorKey: network])))
    #expect(!SocketRouteError.matches(NSError(domain: MTRErrorDomain, code: 1, userInfo: ["errorCode": 42])))
    #expect(!SocketRouteError.matches(NSError(domain: MTRErrorDomain, code: 3, userInfo: ["errorCode": 33554497])))
    #expect(!SocketRouteError.matches(NSError(domain: NSOSStatusErrorDomain, code: 1, userInfo: ["errorCode": 33554497])))
}

@MainActor @Test func routeFailurePreservesPairingAndLogs() {
    let model = DashboardViewModel()
    let error = SocketRouteError(diagnostic: "Read 0x0/0x28/0xa · MTRErrorDomain 1 · General error: 33554497")
    model.failure(error)
    #expect(model.routeIssue == nil)
    model.paired = true
    model.failure(error)
    #expect(model.paired)
    #expect(model.routeIssue != nil)
    #expect(model.summary == model.routeIssue?.title)
    #expect(model.lines.last?.contains("33554497") == true)
    model.failure(DiagnosticError("Unrelated error"))
    #expect(model.routeIssue == nil)
}

@Test func timeoutOnlyIndicatesRoutingFailureWithoutLocalIPv6() {
    let timeout = NSError(domain: MTRErrorDomain, code: MTRError.Code.timeout.rawValue)
    #expect(SocketRouteError.matches(timeout) == (SocketRouteIssue.current == .missingIPv6))
}
