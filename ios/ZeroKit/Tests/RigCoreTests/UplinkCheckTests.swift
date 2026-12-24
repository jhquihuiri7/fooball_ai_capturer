import Foundation
import XCTest

import RigCore

/// Una red de mentira: confirma lo que le cabe, una ida y vuelta después. El reloj lo mueve la prueba.
private final class FakeLink: UplinkLink {
    let capBps: Double
    let rttS: Double
    private(set) var sent = 0
    var clock = 0.0
    private var freeAt = 0.0
    private var inFlight: [(confirmedAt: Double, bytes: Int)] = []

    init(capMbps: Double, rttS: Double = 0.1) {
        capBps = capMbps * 1e6
        self.rttS = rttS
    }

    func send(_ data: Data) throws -> Int {
        freeAt = max(clock, freeAt) + Double(data.count) * 8 / capBps
        inFlight.append((freeAt + rttS, data.count))
        sent += data.count
        return data.count
    }

    func uplinkState() throws -> UplinkLinkState {
        inFlight.removeAll { $0.confirmedAt <= clock }
        return UplinkLinkState(unconfirmedBytes: inFlight.reduce(0) { $0 + $1.bytes }, resent: 0.02, rttMs: rttS * 1000)
    }
}

final class UplinkCheckTests: XCTestCase {
    private func check(_ link: FakeLink, videoBps: Int = 6_000_000, connectS: Double = 0.2,
                       isCancelled: () -> Bool = { false }) throws -> UplinkCheck? {
        try UplinkCheck.run(over: link, videoBps: videoBps, connectS: connectS, now: { link.clock },
                            wait: { link.clock += $0 }, isCancelled: isCancelled)
    }

    func testUnaRedQueSobraPasaLosTresTramos() throws {
        let link = FakeLink(capMbps: 50)
        let r = try XCTUnwrap(try check(link))
        XCTAssertEqual(r.stepsPassed, UplinkCheck.steps)
        XCTAssertEqual(Double(r.confirmedBps), 6.9e6, accuracy: 0.3e6)
        XCTAssertEqual(r.rttMs, 100)
        XCTAssertEqual(r.resent, 0.02)
        XCTAssertLessThan(link.clock, 8, "se hace antes de cada partido: no puede tardar")
        XCTAssertLessThan(link.sent, 5_000_000, "y gasta datos")
    }

    func testUnaRedJustaDiceLoQueDaYSePara() throws {
        for (cap, pasa) in [(6.0, 2), (5.0, 2), (3.5, 1), (1.0, 0)] {
            let link = FakeLink(capMbps: cap)
            let r = try XCTUnwrap(try check(link))
            XCTAssertEqual(r.stepsPassed, pasa, "\(cap) Mbit/s")
            XCTAssertEqual(Double(r.confirmedBps), cap * 1e6, accuracy: cap * 0.1e6, "\(cap) Mbit/s")
        }
    }

    func testA720pPideLaMitad() throws {
        XCTAssertEqual(try check(FakeLink(capMbps: 4), videoBps: 3_000_000)?.stepsPassed, 3)
        XCTAssertEqual(try check(FakeLink(capMbps: 4))?.stepsPassed, 1)
    }

    /// Un satélite de los altos: 600 ms de ida y vuelta, y tarda 1,2 s en conectar.
    func testElRetardoNoCuentaComoFaltaDeSubida() throws {
        XCTAssertEqual(try check(FakeLink(capMbps: 50, rttS: 0.6), connectS: 1.2)?.stepsPassed, 3)
    }

    func testCancelarLaCortaYNoDiceNada() throws {
        let link = FakeLink(capMbps: 50)
        XCTAssertNil(try check(link, isCancelled: { link.clock > 1 }))
        XCTAssertLessThan(link.clock, 1.1)
    }
}
