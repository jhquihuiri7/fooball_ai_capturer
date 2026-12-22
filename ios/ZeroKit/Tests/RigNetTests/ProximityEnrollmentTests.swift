import Foundation
import RigCore
import XCTest

@testable import RigNet

/// El alta acercando los iPhone, sin radio: los bytes de uno entran en el otro.
final class ProximityEnrollmentTests: XCTestCase {
    private let s = Data(repeating: 0x42, count: RigSecretQr.secretBytes)

    private final class Cofre { var guardado: String? }
    private struct Roto: Error {}

    private func pareja() -> (a: ProximityEnrollment, b: ProximityEnrollment, ca: Cofre, cb: Cofre) {
        let a = ProximityEnrollment(initiator: true, name: "iPhone 17") { self.s }
        let b = ProximityEnrollment(initiator: false, name: "iPhone 16 Pro")
        let ca = Cofre(), cb = Cofre()
        a.save = { ca.guardado = $0 }
        b.save = { cb.guardado = $0 }
        return (a, b, ca, cb)
    }

    /// Entrega lo de `de` a `a` y lo que conteste, de vuelta, hasta que nadie diga nada.
    private func cruza(_ mensajes: [Data], a destino: ProximityEnrollment, de origen: ProximityEnrollment,
                       visto: ((Data) -> Void)? = nil) throws {
        for m in mensajes {
            visto?(m)
            try cruza(try destino.receive(m), a: origen, de: destino, visto: visto)
        }
    }

    func testLosDosConfirmanYTienenElMismoSecretoNuevo() throws {
        let (a, b, ca, cb) = pareja()
        var cable: [Data] = []
        let mira: (Data) -> Void = { cable.append($0) }
        try cruza(a.start(), a: b, de: a, visto: mira)
        XCTAssertNotNil(a.code)
        XCTAssertEqual(a.code, b.code)
        XCTAssertEqual(a.peerName, "iPhone 16 Pro")
        XCTAssertEqual(b.peerName, "iPhone 17")

        var token = Data()
        b.onPeerToken = { token = $0 }
        try cruza(a.send(token: Data("token".utf8)), a: b, de: a, visto: mira)
        XCTAssertEqual(token, Data("token".utf8))

        try cruza(b.confirm(), a: a, de: b, visto: mira)
        XCTAssertNil(ca.guardado, "con un solo sí no se guarda nada")
        XCTAssertNil(cb.guardado)

        try cruza(a.confirm(), a: b, de: a, visto: mira)
        XCTAssertTrue(a.done && b.done)
        XCTAssertEqual(ca.guardado, s.base64EncodedString())
        XCTAssertEqual(cb.guardado, s.base64EncodedString())
        for m in cable {
            XCTAssertFalse(String(decoding: m, as: UTF8.self).contains(s.base64EncodedString()))
        }
    }

    func testQuienSePoneEnMedioNoConsigueElMismoCodigo() throws {
        // M habla con A como si fuera B, y con B como si fuera A.
        let (a, b, _, _) = pareja()
        let mParaA = ProximityEnrollment(initiator: false, name: "iPhone 16 Pro")
        let mParaB = ProximityEnrollment(initiator: true, name: "iPhone 17")
        try cruza(a.start(), a: mParaA, de: a)
        try cruza(mParaB.start(), a: b, de: mParaB)
        XCTAssertNotNil(a.code)
        XCTAssertNotNil(b.code)
        // Coinciden una vez de cada millón: si falla, repetir.
        XCTAssertNotEqual(a.code, b.code)
    }

    func testCambiarLaClaveDespuesDelCompromisoSeNota() throws {
        let (a, b, _, _) = pareja()
        let otro = ProximityEnrollment(initiator: true, name: "otro")
        let suCommit = try otro.start()
        let clave = try b.receive(try XCTUnwrap(a.start().first))
        let abre = try otro.receive(try XCTUnwrap(clave.first))
        XCTAssertFalse(suCommit.isEmpty)
        XCTAssertThrowsError(try b.receive(try XCTUnwrap(abre.first))) {
            XCTAssertEqual($0 as? ProximityEnrollment.Failure, .commitment)
        }
        XCTAssertTrue(b.failed)
    }

    func testElPrimeroQueLosMideJuntosAvisaAlOtro() throws {
        let (a, b, ca, cb) = pareja()
        try cruza(a.start(), a: b, de: a)
        var avisos = 0
        b.onPeerNear = { avisos += 1 }
        try cruza(a.sendNear(), a: b, de: a)
        XCTAssertEqual(avisos, 1)
        // Estar juntos no da de alta a nadie: siguen faltando los dos toques.
        XCTAssertFalse(a.done || b.done)
        XCTAssertNil(ca.guardado)
        XCTAssertNil(cb.guardado)
    }

    func testUnMensajeRepetidoODevueltoNoVale() throws {
        let (a, b, _, _) = pareja()
        try cruza(a.start(), a: b, de: a)
        let ok = try XCTUnwrap(a.confirm().first)
        XCTAssertThrowsError(try a.receive(ok), "el propio, devuelto")
        _ = try b.receive(ok)
        XCTAssertThrowsError(try b.receive(ok), "el mismo dos veces")
    }

    func testSiElOtroNoPuedeGuardarNoGuardaNinguno() throws {
        let (a, b, ca, _) = pareja()
        b.save = { _ in throw Roto() }
        try cruza(a.start(), a: b, de: a)
        try cruza(b.confirm(), a: a, de: b)
        XCTAssertThrowsError(try cruza(a.confirm(), a: b, de: a)) {
            XCTAssertEqual($0 as? ProximityEnrollment.Failure, .peerCouldNotSave)
        }
        XCTAssertNil(ca.guardado)
        XCTAssertFalse(a.done || b.done)
    }

    func testCancelarSeDiceEnElOtro() {
        let (a, _, _, _) = pareja()
        XCTAssertThrowsError(try a.receive(ProximityEnrollment.cancelMessage())) {
            XCTAssertEqual($0 as? ProximityEnrollment.Failure, .cancelledByPeer)
        }
    }

    func testConfirmarSinClaveNoHaceNada() throws {
        XCTAssertTrue(try pareja().a.confirm().isEmpty)
    }
}
