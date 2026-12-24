import Foundation
import XCTest

@testable import RigCore

/// Que el segundo iPhone no publique nunca en el servidor de otro partido (A-03).
final class ServerAccessTests: XCTestCase {
    private final class MemoryStore: TextStore, @unchecked Sendable {
        var text: String?
        func read() -> String? { text }
        func write(_ text: String) { self.text = text }
        func delete() { text = nil }
    }

    private struct Casos: Decodable {
        struct Caso: Decodable { let name: String; let qr: String }
        let now_s: Int64
        let cases: [Caso]
    }

    private let propio = MemoryStore()
    private let prestado = MemoryStore()
    private lazy var acceso = ServerAccess(own: propio, borrowed: prestado)
    private var ahora: Int64 = 0
    private var bueno = ""

    override func setUpWithError() throws {
        let url = try XCTUnwrap(Bundle.module.url(
            forResource: "vps_pairing_cases", withExtension: "json", subdirectory: "Fixtures"
        ))
        let casos = try JSONDecoder().decode(Casos.self, from: Data(contentsOf: url))
        ahora = casos.now_s
        bueno = try XCTUnwrap(casos.cases.first { $0.name == "del_vps" }).qr
    }

    func testMandaElDelPrincipalYAlCerrarVuelveElSuyo() throws {
        propio.text = "el de otra organización, que caduca más tarde"
        try acceso.borrow(bueno, nowS: ahora)
        XCTAssertEqual(try acceso.current(), bueno)
        try acceso.giveBack()
        XCTAssertEqual(try acceso.current(), propio.text)
        XCTAssertNil(prestado.text)
    }

    func testUnoPrestadoCaducadoOQueNoSeLeeNoEntra() throws {
        propio.text = "el suyo"
        XCTAssertThrowsError(try acceso.borrow(bueno, nowS: ahora + 13 * 3600))
        XCTAssertThrowsError(try acceso.borrow("{}", nowS: ahora))
        XCTAssertEqual(try acceso.current(), "el suyo")
    }

    func testElNuevoDeEsteIPhoneQuitaElPrestado() throws {
        prestado.text = "uno viejo"
        XCTAssertThrowsError(try acceso.save("{\"v\":2}"))
        XCTAssertEqual(try acceso.current(), "uno viejo")
        try acceso.save("  \(bueno)\n")
        XCTAssertEqual(try acceso.current(), bueno)
        XCTAssertNil(prestado.text)
        try acceso.clear()
        XCTAssertNil(try acceso.current())
    }
}
