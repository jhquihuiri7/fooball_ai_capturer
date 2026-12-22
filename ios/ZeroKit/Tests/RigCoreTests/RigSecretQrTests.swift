import Foundation
import XCTest

@testable import RigCore

/// El QR de alta del soporte (IOS-97): de un móvil al otro, de un solo uso.
final class RigSecretQrTests: XCTestCase {
    private let ahora: Int64 = 1_800_000_000
    private let s = Data(repeating: 0x5A, count: RigSecretQr.secretBytes)

    private func alta() -> RigSecretQr { .fresh(nowS: ahora) { self.s } }

    func testElOtroMovilLeeElMismoSecreto() throws {
        let leido = try RigSecretQr.parse(alta().text, nowS: ahora + 1)
        XCTAssertEqual(leido, alta())
        // Lo guardado es lo que abre el enlace.
        XCTAssertEqual(RigSecretSource.resolve(environment: nil, stored: leido.keychainText) { _ in }, s)
    }

    func testCadaAltaLlevaUnSecretoNuevo() {
        let a = RigSecretQr.fresh(nowS: ahora), b = RigSecretQr.fresh(nowS: ahora)
        XCTAssertEqual(a.secret.count, RigSecretQr.secretBytes)
        XCTAssertNotEqual(a.secret, b.secret)
    }

    func testCaduca() {
        XCTAssertNoThrow(try RigSecretQr.parse(alta().text, nowS: ahora + RigSecretQr.ttlS - 1))
        falla(alta().text, .expired, nowS: ahora + RigSecretQr.ttlS)
    }

    func testLosDemasQrNoValen() {
        falla("", .notRigQr)
        falla("https://pod.example/#mando=a.b", .notRigQr)
        falla(#"{"v":1,"srt":{}}"#, .notRigQr)
        falla(#"{"zero_rig":2,"s":"","exp":1900000000}"#, .version)
        falla(#"{"zero_rig":1,"s":"%%","exp":1900000000}"#, .malformed)
        // Un secreto corto no entra.
        falla(#"{"zero_rig":1,"s":"AQID","exp":1900000000}"#, .malformed)
        falla(#"{"zero_rig":1,"s":"\#(s.base64EncodedString())"}"#, .malformed)
    }

    func testElQrDeAltaNoPasaPorUnQrSoporteDelVps() {
        XCTAssertThrowsError(try VpsPairing.parse(alta().text)) {
            XCTAssertEqual($0 as? VpsPairingError, .notSupport)
        }
    }

    func testNiLaDescripcionNiLosErroresLlevanElSecreto() {
        XCTAssertFalse("\(alta())".contains(alta().keychainText))
        XCTAssertThrowsError(try RigSecretQr.parse(alta().text, nowS: ahora + 999)) {
            XCTAssertFalse("\($0)".contains(self.alta().keychainText))
        }
    }

    private func falla(_ texto: String, _ error: RigSecretQrError, nowS: Int64? = nil, line: UInt = #line) {
        XCTAssertThrowsError(try RigSecretQr.parse(texto, nowS: nowS ?? ahora), line: line) {
            XCTAssertEqual($0 as? RigSecretQrError, error, line: line)
        }
    }
}
