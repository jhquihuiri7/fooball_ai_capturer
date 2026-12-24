import XCTest

import RigCore
@testable import RigMedia

/// El director en vivo del maestro (IOS-73) con detecciones «grabadas»: un grupo de
/// jugadores que el detector ve en la cámara derecha y que el director tiene que seguir.
final class DirectorServiceTests: XCTestCase {
    private func soporte() throws -> RigModel {
        let intr = try CameraIntrinsics.fromHfov(width: 1920, height: 1080, hfovRad: 106 * .pi / 180)
        let yaw = RigConstants.defaultRigYawDeg * .pi / 180
        let pitch = RigConstants.defaultRigPitchDeg * .pi / 180
        return RigModel(
            left: RigCamera(intrinsics: intr, pose: CameraPose(yawRad: -yaw, pitchRad: pitch)),
            right: RigCamera(intrinsics: intr, pose: CameraPose(yawRad: yaw, pitchRad: pitch))
        )
    }

    /// Las cajas que daría el detector de una cámara para jugadores en estas direcciones.
    private func cajas(_ rig: RigModel, _ side: CameraSide, _ dirs: [RigDirection]) -> [PlayerDetection] {
        dirs.compactMap { d in
            guard let (x, y) = rig.project(side, direction: d) else { return nil }
            return PlayerDetection(x1: x - 10, y1: y - 60, x2: x + 10, y2: y, playerClass: .player, score: 0.9)
        }
    }

    func testSigueAlGrupoYEmparejaPorInstante() throws {
        let rig = try soporte()
        let loop = try DirectorLoop(
            rig: rig, canvas: CylindricalCanvas.fit(rig, pitchLimitsRad: (-0.5, 0.1)),
            width: 1280, height: 720, plan: ShotPlan.at(), frameDurationMs: 1000.0 / 30
        )
        let director = DirectorService(loop: loop)
        let cadencia = DetectionCadence()
        let grupo = (0..<10).map { RigDirection(yawRad: 0.45 + 0.01 * Double($0 - 5), pitchRad: -0.2) }
        let inicio = try director.tick(targetRigMs: 0).view.yawRad
        var ultimo = inicio
        var k: Int64 = 1
        for n in 1...(30 * 15) {
            let t = Int64((Double(n) * 1000 / 30).rounded())
            while cadencia.instant(k) <= t {
                let tk = cadencia.instant(k)
                // Los dos móviles mandan su ciclo; el izquierdo no ve al grupo.
                director.receive(side: .right, targetRigMs: tk, detections: cajas(rig, .right, grupo))
                director.receive(side: .left, targetRigMs: tk, detections: cajas(rig, .left, grupo))
                k += 1
            }
            let (v, hist) = try director.tick(targetRigMs: t)
            XCTAssertEqual(v.targetRigMs, t)
            XCTAssertLessThanOrEqual(hist.count, LinkConstants.viewHistory)
            ultimo = v.yawRad
        }
        XCTAssertGreaterThan(ultimo, inicio + 0.2, "la cámara virtual va hacia el grupo")
        XCTAssertEqual(ultimo, 0.45, accuracy: 0.15)
        XCTAssertEqual(director.pairing.complete, Int(k - 1), "todas las parejas, con desfase cero")
        XCTAssertEqual(director.pairing.maxAbsSkewNs, 0)
        XCTAssertEqual(director.cyclesIngested, Int(k - 1))
    }

    func testConLaIaDeLaEscaleraApagadaIgnoraLasCajasYVaAlPlanoAbierto() throws {
        // L2 en cualquiera de los dos móviles (IOS-06): la común apaga la IA del director, que
        // ignora lo que aún llegue y vuelve al plano abierto, centrado.
        let rig = try soporte()
        let loop = try DirectorLoop(
            rig: rig, canvas: CylindricalCanvas.fit(rig, pitchLimitsRad: (-0.5, 0.1)),
            width: 1280, height: 720, plan: ShotPlan.at(), frameDurationMs: 1000.0 / 30
        )
        let director = DirectorService(loop: loop)
        var maestro = LadderGovernor()
        maestro.setPeer(level: .l2)  // el esclavo, caliente
        director.setAI(enabled: maestro.actions(isMaster: true).aiEnabled)
        let grupo = [RigDirection(yawRad: 0.5, pitchRad: -0.2)]
        var t: Int64 = 0
        for k in 1...(30 * 20) {
            t = Int64((Double(k) * 1000 / 30).rounded())
            if k % 4 == 0 {
                director.receive(side: .right, targetRigMs: t, detections: cajas(rig, .right, grupo))
                director.receive(side: .left, targetRigMs: t, detections: cajas(rig, .left, grupo))
            }
            _ = try director.tick(targetRigMs: t)
        }
        let v = try director.tick(targetRigMs: t + 33).view
        XCTAssertEqual(v.hfovRad, loop.limits.hfovHigh, accuracy: 0.05, "el plano más abierto")
        XCTAssertEqual(v.yawRad, (loop.limits.yawLow + loop.limits.yawHigh) / 2, accuracy: 0.05, "centrado")
        XCTAssertNil(loop.evidence, "las cajas no llegaron a la acción")
    }

    func testUnaCamaraSinParejaIngiereCadaCicloAlMomentoYSigueAlGrupo() throws {
        // «Una cámara (sin pareja)», 2026-10-15: sin otro lado, cada ciclo entra al llegar;
        // con el emparejador esperaba `rigPairBufferFrames` ciclos a una pareja que no viene.
        let rig = try soporte()
        let loop = try DirectorLoop.singleCamera(
            rig: rig, side: .right, pitchLimitsRad: (-0.5, 0.1), width: 1280, height: 720,
            plan: ShotPlan.at(), frameDurationMs: 1000.0 / 30
        )
        let director = DirectorService(loop: loop, soloSide: .right)
        let grupo = (0..<10).map { RigDirection(yawRad: 0.45 + 0.01 * Double($0 - 5), pitchRad: -0.2) }
        director.receive(side: .right, targetRigMs: 133, detections: cajas(rig, .right, grupo))
        XCTAssertEqual(director.cyclesIngested, 1, "al momento, sin esperar pareja")
        director.receive(side: .left, targetRigMs: 133, detections: cajas(rig, .left, grupo))
        XCTAssertEqual(director.cyclesIngested, 1, "el otro lado no existe en este modo")
        XCTAssertEqual(director.pairing.emitted, 0, "no pasa por el emparejador")
        XCTAssertEqual(director.pairing.droppedLeft, 0)
        // Aunque alguien pida volver a las dos lentes, se queda en la suya.
        director.setSingleLens(nil)
        XCTAssertEqual(loop.singleLens, .right)
        let cadencia = DetectionCadence()
        var k: Int64 = 2
        var ultimo = try director.tick(targetRigMs: 0).view
        for n in 1...(30 * 15) {
            let t = Int64((Double(n) * 1000 / 30).rounded())
            while cadencia.instant(k) <= t {
                director.receive(side: .right, targetRigMs: cadencia.instant(k), detections: cajas(rig, .right, grupo))
                k += 1
            }
            ultimo = try director.tick(targetRigMs: t).view
            XCTAssertEqual(ultimo.sides, [.right])
        }
        XCTAssertEqual(ultimo.yawRad, 0.45, accuracy: 0.15, "sigue al grupo dentro de su lente")
        XCTAssertEqual(director.cyclesIngested, Int(k - 1))
    }

    func testConOtraGeometriaSigueLoQueMandoElOperador() throws {
        // Calibrar o nivelar con el programa en marcha (IOS-132): el director pasa al soporte nuevo
        // y no se pierde ni el modo, ni la IA apagada, ni el color, ni la lente que quedaba.
        func loop(_ rig: RigModel) throws -> DirectorLoop {
            try DirectorLoop(
                rig: rig, canvas: CylindricalCanvas.fit(rig, pitchLimitsRad: (-0.5, 0.1)),
                width: 1280, height: 720, plan: ShotPlan.at(), frameDurationMs: 1000.0 / 30
            )
        }
        let antes = try soporte()
        let director = DirectorService(loop: try loop(antes))
        let color = ColorGains(left: [1.1, 1, 0.9], right: [1, 1, 1])
        director.setMode(.fixedWide)
        director.setAI(enabled: false)
        director.setGains(color)
        director.setSingleLens(.left)
        _ = try director.tick(targetRigMs: 33)

        let abajo = CameraPose(pitchRad: -20 * .pi / 180).matrix().transposed.applied(to: Vec3(0, 1, 0))
        let nuevo = try loop(antes.leveled(by: .left, down: abajo))
        director.replace(loop: nuevo)
        XCTAssertEqual(nuevo.mode, .fixedWide)
        XCTAssertFalse(nuevo.aiEnabled)
        XCTAssertEqual(nuevo.singleLens, .left)
        let (vista, historia) = try director.tick(targetRigMs: 67)
        XCTAssertEqual(vista.sides, [.left])
        XCTAssertEqual(vista.gains, color)
        XCTAssertEqual(historia.map(\.targetRigMs), [33, 67], "las vistas de antes siguen en el mensaje")

        // Y con las dos lentes otra vez, manda el soporte nuevo.
        director.setSingleLens(nil)
        director.setMode(.auto)
        XCTAssertNil(nuevo.singleLens)
        XCTAssertEqual(nuevo.mode, .auto)
    }

    func testSoloUnaCamaraSigueDirigiendoYPlanoAbiertoSeQuedaQuieto() throws {
        let rig = try soporte()
        let loop = try DirectorLoop(
            rig: rig, canvas: CylindricalCanvas.fit(rig, pitchLimitsRad: (-0.5, 0.1)),
            width: 1280, height: 720, plan: ShotPlan.at(), frameDurationMs: 1000.0 / 30
        )
        let director = DirectorService(loop: loop)
        director.setMode(.fixedWide)
        let quieto = try director.tick(targetRigMs: 0).view
        for k in 1...40 {
            director.receive(side: .right, targetRigMs: Int64(133 * k),
                             detections: cajas(rig, .right, [RigDirection(yawRad: 0.5, pitchRad: -0.2)]))
        }
        let luego = try director.tick(targetRigMs: 40 * 133).view
        XCTAssertEqual(luego.yawRad, quieto.yawRad, accuracy: 1e-6, "plano abierto: no persigue")
        XCTAssertGreaterThan(director.pairing.orphanRight, 30, "sin izquierda, huérfanos de la derecha")
    }
}
