// Nivelar el soporte con la vertical que mide un móvil (REF-74, IOS-131; réplica de
// `RigModel.leveled` de libs/vision/rig.py, contra los dorados de rig.json).

import Foundation

extension CameraMount {
    /// Hacia dónde tira la gravedad en los ejes de la cámara con la imagen derecha (X a la derecha, Y
    /// hacia abajo, Z hacia delante), a partir de la que da CoreMotion.
    ///
    /// CoreMotion la da en los ejes del móvil: X hacia la derecha de la pantalla en vertical, Y hacia
    /// arriba y Z saliendo de ella. El búfer de la cámara trasera sale derecho con el móvil apaisado y
    /// su parte de arriba a la izquierda: ahí la derecha de la imagen es −Y, su abajo −X y el fondo −Z.
    /// El móvil montado cabeza abajo endereza la imagen con media vuelta, que cambia las dos primeras.
    public static func down(gravity g: Vec3, upsideDown: Bool) -> Vec3 {
        let sentido: Double = upsideDown ? -1 : 1
        return Vec3(-g.y * sentido, -g.x * sentido, -g.z)
    }

    /// La inclinación y el alabeo de la cámara respecto al suelo (yaw 0), de esa vertical. Es la fila
    /// central de `CameraPose.matrix()`, que solo depende de los dos.
    public static func attitude(down: Vec3) -> CameraPose {
        let norma = max(down.norm, .leastNormalMagnitude)
        return CameraPose(
            pitchRad: asin(min(1, max(-1, -down.z / norma))), rollRad: atan2(down.x, down.y)
        )
    }
}

extension RigModel {
    /// Cuánto giran las cámaras al pasar a `other`, en rad: la mayor de las dos. Es lo que decide si
    /// merece la pena cambiar de geometría con el programa en marcha.
    public func tiltChangeRad(to other: RigModel) -> Double {
        CameraSide.allCases.map { side in
            let r = rotation(side).transposed.multiplied(by: other.rotation(side))
            return acos(min(1, max(-1, (r[0, 0] + r[1, 1] + r[2, 2] - 1) / 2)))
        }.max() ?? 0
    }

    /// El mismo soporte, girado entero para que la vertical medida por el móvil de `side` sea su
    /// eje Y. Las dos cámaras giran juntas, así que el cosido no cambia, y el yaw se recentra.
    ///
    /// Comparar las dos imágenes no dice cómo está el conjunto respecto al suelo: la calibración deja
    /// la inclinación de partida (−8°). Falla si el giro pasa de `rigLevelMaxDeg`: ese móvil no
    /// está montado como dice su lado.
    public func leveled(by side: CameraSide, down: Vec3) throws -> RigModel {
        let norma = down.norm
        guard norma > 0 else { throw RigError.message("la vertical medida no tiene dirección") }
        let g = rotation(side).applied(to: down.scaled(by: 1 / norma))
        guard g.y >= cos(RigConstants.rigLevelMaxDeg * .pi / 180) else {
            let grados = Int((acos(min(1, max(-1, g.y))) * 180 / .pi).rounded())
            throw RigError.message(
                "nivelar pide girar el soporte \(grados)°: el móvil no va como dice su lado"
            )
        }
        // Rodrigues de `g` a (0, 1, 0): el giro más corto, con eje horizontal.
        let cruz = Mat3(rows: [0, -g.x, 0, g.x, 0, g.z, 0, -g.z, 0])
        let cruz2 = cruz.multiplied(by: cruz)
        var giro = Mat3.identity
        for i in giro.values.indices { giro.values[i] += cruz.values[i] + cruz2.values[i] / (1 + g.y) }
        let izquierda = CameraPose.fromMatrix(giro.multiplied(by: rotation(.left)))
        let derecha = CameraPose.fromMatrix(giro.multiplied(by: rotation(.right)))
        let centro = CameraPose(yawRad: -(izquierda.yawRad + derecha.yawRad) / 2).matrix()
        func centrada(_ pose: CameraPose) -> CameraPose {
            CameraPose.fromMatrix(centro.multiplied(by: pose.matrix()))
        }
        return RigModel(
            left: RigCamera(intrinsics: camera(.left).intrinsics, pose: centrada(izquierda)),
            right: RigCamera(intrinsics: camera(.right).intrinsics, pose: centrada(derecha))
        )
    }
}
