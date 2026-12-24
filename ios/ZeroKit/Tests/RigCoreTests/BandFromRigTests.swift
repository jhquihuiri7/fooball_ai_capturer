// Qué mira el detector sin calibrar el campo (IOS-131): el porte de band_from_rig contra sus dorados,
// la vertical de CoreMotion en los ejes de la cámara y la franja de respaldo.

import XCTest
@testable import RigCore

final class BandFromRigTests: XCTestCase {
    private static let gradosARad = Double.pi / 180

    private func lente(_ hfovGrados: Double) throws -> CameraIntrinsics {
        try CameraIntrinsics.fromHfov(width: 3840, height: 2160, hfovRad: hfovGrados * Self.gradosARad)
    }

    func testLaFranjaDelHorizonteAlBordeContraSusDorados() throws {
        var corridos = 0
        for caso in try Golden.loadDocument(named: "band.json").cases where caso.fn == "band_from_rig" {
            guard let crudo = try caso.inputs.field("rig").jsonObject() as? [String: Any],
                  let lado = CameraSide(rawValue: try caso.inputs.string("side"))
            else { throw GoldenError.message("\(caso.name): entradas") }
            let banda = try BandGeometry.fromRig(camera: RigModel.fromDictionary(crudo).camera(lado), side: lado)
            if let fallo = Golden.mismatch(
                actual: GoldenValue.from(json: banda.toDictionary()),
                expected: try caso.expected.field("band"), tol: caso.tol, path: "\(caso.name).band"
            ) {
                XCTFail(fallo)
            }
            XCTAssertNoThrow(try banda.checkFitsDetector(), caso.name)
            corridos += 1
        }
        XCTAssertEqual(corridos, 4)
    }

    /// El móvil apaisado con su parte de arriba a la izquierda (el derecho del soporte) y el que va
    /// cabeza abajo (el izquierdo), los dos inclinados 18° hacia la cancha.
    func testLaGravedadDelMovilDaLaInclinacionDeLaCamara() {
        let (c, s) = (cos(18 * Self.gradosARad), sin(18 * Self.gradosARad))
        for (gravedad, cabezaAbajo) in [(Vec3(-c, 0, -s), false), (Vec3(c, 0, -s), true)] {
            let abajo = CameraMount.down(gravity: gravedad, upsideDown: cabezaAbajo)
            XCTAssertEqual(abajo.y, c, accuracy: 1e-12)
            let pose = CameraMount.attitude(down: abajo)
            XCTAssertEqual(pose.pitchRad, -18 * Self.gradosARad, accuracy: 1e-12)
            XCTAssertEqual(pose.rollRad, 0, accuracy: 1e-12)
        }
        // La pantalla mirando al techo es la cámara mirando al suelo.
        let techo = CameraMount.attitude(down: CameraMount.down(gravity: Vec3(0, 0, -1), upsideDown: false))
        XCTAssertEqual(techo.pitchRad, -.pi / 2, accuracy: 1e-6)
    }

    func testLaActitudEsLaInversaDeLaPose() {
        let pose = CameraPose(yawRad: 0.4, pitchRad: -0.31, rollRad: 0.07)
        let abajo = pose.matrix().transposed.applied(to: Vec3(0, 1, 0))
        let vuelta = CameraMount.attitude(down: abajo.scaled(by: 9.81))
        XCTAssertEqual(vuelta.pitchRad, pose.pitchRad, accuracy: 1e-12)
        XCTAssertEqual(vuelta.rollRad, pose.rollRad, accuracy: 1e-12)
    }

    func testAUnaXSeVeDelHorizonteAlBordeDeAbajo() throws {
        let intr = try lente(70)
        let abajo = CameraPose(pitchRad: -12 * Self.gradosARad).matrix().transposed.applied(to: Vec3(0, 1, 0))
        let banda = try BandGeometry.measured(intrinsics: intr, side: .right, down: abajo)
        let horizonte = intr.cy + intr.fy * tan(-12 * Self.gradosARad)
        XCTAssertLessThan(Double(banda.rowTop), horizonte)
        XCTAssertGreaterThan(banda.rowTop, 0)
        XCTAssertEqual(banda.rowBottom, 2160)
        XCTAssertEqual(banda.layout.regions.count, 2)
        // Los del fondo, a ×0,5: el doble de píxeles por grado que a 0,5×.
        XCTAssertEqual(banda.scaleAtRow(horizonte), 2, accuracy: 1e-9)
    }

    func testLadeadoPideMasMargenSobreElHorizonte() throws {
        let intr = try lente(106)
        func arriba(_ rollGrados: Double) throws -> Int {
            let pose = CameraPose(pitchRad: -12 * Self.gradosARad, rollRad: rollGrados * Self.gradosARad)
            let abajo = pose.matrix().transposed.applied(to: Vec3(0, 1, 0))
            return try BandGeometry.measured(intrinsics: intr, side: .left, down: abajo).rowTop
        }
        XCTAssertEqual(try arriba(2), try arriba(0))
        XCTAssertLessThan(try arriba(8), try arriba(0) - 100)
    }

    func testSinInclinacionVaCentradaYConLaUltraEsLaDeSiempre() throws {
        let ultra = try BandGeometry.measured(intrinsics: lente(106), side: .left, down: nil)
        XCTAssertEqual([ultra.rowTop, ultra.rowBottom], [504, 1656])
        XCTAssertEqual(ultra.layout.regions[0].dstW, 1920)
        XCTAssertEqual(ultra.layout.regions[0].scale, 2, accuracy: 1e-12)

        let unaX = try BandGeometry.measured(intrinsics: lente(70), side: .left, down: nil)
        XCTAssertEqual([unaX.rowTop, unaX.rowBottom], [0, 2160])
        XCTAssertEqual(unaX.layout.regions[0].dstW, 1024)
        XCTAssertNoThrow(try unaX.checkFitsDetector())

        // Montado al revés de como dice su lado, la inclinación no vale: centrada.
        let alReves = try BandGeometry.measured(intrinsics: lente(70), side: .left, down: Vec3(0, -1, 0))
        XCTAssertEqual(alReves, unaX)
        // Mirando al cielo no hay horizonte en la imagen: centrada también.
        let alCielo = CameraPose(pitchRad: 50 * Self.gradosARad).matrix().transposed.applied(to: Vec3(0, 1, 0))
        XCTAssertEqual(try BandGeometry.measured(intrinsics: lente(70), side: .left, down: alCielo), unaX)
    }

    /// Con el programa en marcha solo se cambia de geometría si el soporte se movió de verdad
    /// (IOS-132). Los grados son los de la referencia para el mismo soporte.
    func testCuantoGiraElSoporteAlNivelarlo() throws {
        let camara = RigCamera(intrinsics: try lente(70), pose: CameraPose(yawRad: -0.4, pitchRad: -0.14))
        let rig = RigModel(left: camara, right: camara.con(yawRad: 0.4))
        func nivelado(_ grados: Double) throws -> RigModel {
            let abajo = CameraPose(pitchRad: grados * Self.gradosARad).matrix().transposed.applied(to: Vec3(0, 1, 0))
            return try rig.leveled(by: .left, down: abajo)
        }
        XCTAssertEqual(rig.tiltChangeRad(to: rig), 0, accuracy: 1e-6)
        XCTAssertEqual(rig.tiltChangeRad(to: try nivelado(-18)) / Self.gradosARad, 10.0056, accuracy: 1e-3)
        let baile = rig.tiltChangeRad(to: try nivelado(-8.3)) / Self.gradosARad
        XCTAssertEqual(baile, 0.2790, accuracy: 1e-3)
        XCTAssertLessThan(baile, RigConstants.rigLevelMinDeg, "lo que baila un móvil quieto no cambia nada")
    }

    func testNivelarUnMovilAlRevesFalla() throws {
        let camara = RigCamera(intrinsics: try lente(70), pose: CameraPose(yawRad: -0.4, pitchRad: -0.14))
        let rig = RigModel(left: camara, right: camara.con(yawRad: 0.4))
        XCTAssertThrowsError(try rig.leveled(by: .left, down: Vec3(0, -1, 0))) { error in
            XCTAssertTrue("\(error)".contains("no va como dice su lado"), "\(error)")
        }
        XCTAssertThrowsError(try rig.leveled(by: .left, down: Vec3(0, 0, 0)))
    }
}

private extension RigCamera {
    func con(yawRad: Double) -> RigCamera {
        RigCamera(intrinsics: intrinsics, pose: CameraPose(yawRad: yawRad, pitchRad: pose.pitchRad))
    }
}
