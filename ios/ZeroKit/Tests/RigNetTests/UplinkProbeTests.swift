import CSrt
import Darwin
import Foundation
import XCTest

import RigCore
import RigNet

/// Un servidor SRT dentro de la prueba: acepta una conexión y cuenta lo que SRT le entrega. No
/// necesita ninguna herramienta instalada.
private final class SrtSink: @unchecked Sendable {
    let port = SrtTestSupport.freeUdpPort()
    private let listener: SRTSOCKET
    private let lock = NSLock()
    private var read = 0

    var bytesRead: Int {
        lock.lock(); defer { lock.unlock() }
        return read
    }

    init(passphrase: String) {
        SrtLibrary.start()
        listener = csrt_create_socket()
        let key = Array(passphrase.utf8)
        XCTAssertNotEqual(csrt_setsockflag(listener, SRTO_PASSPHRASE, key, Int32(key.count)), SRT_ERROR)
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        let bound = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                csrt_bind(listener, $0, Int32(MemoryLayout<sockaddr_in>.size))
            }
        }
        XCTAssertNotEqual(bound, SRT_ERROR)
        XCTAssertNotEqual(csrt_listen(listener, 1), SRT_ERROR)
        Thread.detachNewThread { [self] in
            let peer = csrt_accept(listener, nil, nil)
            guard peer != SRT_INVALID_SOCK else { return }
            var buffer = [CChar](repeating: 0, count: 2048)
            while true {
                let n = csrt_recv(peer, &buffer, Int32(buffer.count))
                guard n > 0 else { break }
                lock.lock()
                read += Int(n)
                lock.unlock()
            }
            csrt_close(peer)
        }
    }

    func close() { csrt_close(listener) }
}

final class UplinkProbeTests: XCTestCase {
    private let frase = "frase-de-paso-del-banco"

    private func target(_ port: UInt16, passphrase: String? = nil) -> ProgramSrtTarget {
        ProgramSrtTarget(host: "127.0.0.1", port: port, user: "maestro", pass: "clave", passphrase: passphrase ?? frase)
    }

    /// Por SRT de verdad: cabe todo, y el servidor no llega a leer nada.
    func testMideSinQueElServidorLeaNada() throws {
        let sink = SrtSink(passphrase: frase)
        defer { sink.close() }
        let r = try XCTUnwrap(try UplinkProbe().run(to: target(sink.port), videoBps: 3_000_000))
        print("subida · \(r)")
        XCTAssertEqual(r.stepsPassed, UplinkCheck.steps)
        XCTAssertGreaterThan(r.confirmedBps, 3_000_000)
        XCTAssertLessThan(r.resent, 0.05)
        XCTAssertEqual(sink.bytesRead, 0, "si lee algo, MediaMTX podría cortar o publicar")
    }

    func testCancelarLaCortaEnSeguida() throws {
        let sink = SrtSink(passphrase: frase)
        defer { sink.close() }
        let probe = UplinkProbe()
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) { probe.cancel() }
        let start = Date()
        XCTAssertNil(try probe.run(to: target(sink.port), videoBps: 3_000_000))
        XCTAssertLessThan(Date().timeIntervalSince(start), 3)
    }

    func testSinNadieAlOtroLadoYConOtraClave() {
        XCTAssertThrowsError(try UplinkProbe(connectTimeoutMs: 200).run(to: target(SrtTestSupport.freeUdpPort()), videoBps: 3_000_000)) {
            guard case SrtError.timeout = $0 else { return XCTFail("\($0)") }
        }
        let sink = SrtSink(passphrase: frase)
        defer { sink.close() }
        XCTAssertThrowsError(try UplinkProbe().run(to: target(sink.port, passphrase: "otra-frase-de-paso"), videoBps: 3_000_000)) {
            guard case SrtError.rejected = $0 else { return XCTFail("\($0)") }
        }
    }
}
