// Qué parte de la imagen mira el detector mientras no haya calibración del campo (IOS-131,
// réplica de `band_from_rig` y `_pack` de libs/vision/band.py).
//
// Con el campo calibrado, la franja la trae band.json (BandGeometry.fromDictionary). Sin él, que
// es lo de todos los partidos hasta ahora, sale de la lente y de la inclinación del móvil.

import Foundation

extension BandGeometry {
    /// La franja del detector sin calibrar el campo. Con la vertical medida, del horizonte al borde de
    /// abajo; sin ella, o si el móvil está al revés de como dice su lado, centrada en la imagen.
    ///
    /// Hasta IOS-131 siempre iba centrada con 1152 filas: son 43° con la ultra, pero 24° a 1×, y
    /// una cancha pide de 28 a 36. Los jugadores de cerca o los del fondo no se veían.
    public static func measured(
        intrinsics: CameraIntrinsics, side: CameraSide, down: Vec3?
    ) throws -> BandGeometry {
        guard let down, down.y > 0 else { return try centered(intrinsics: intrinsics, side: side) }
        let pose = CameraMount.attitude(down: down)
        // Con el móvil ladeado, el horizonte entra más alto por una esquina que por el centro.
        let esquina = atan(abs(tan(pose.rollRad)) * Double(intrinsics.width) / 2 / intrinsics.fy)
        let margen = max(DetectionSpec.bandHorizonMarginDeg * .pi / 180, esquina)
        let camara = RigCamera(intrinsics: intrinsics, pose: pose)
        if let banda = try? fromRig(camera: camara, side: side, horizonMarginRad: margen) { return banda }
        return try centered(intrinsics: intrinsics, side: side)
    }

    /// Porte de `band_from_rig`: del horizonte, con su margen, al borde de abajo. Si no cabe a ×0,5
    /// entra en mosaico: la mitad de arriba de la ENTRADA sigue a ×0,5, para los jugadores
    /// lejanos, y la de abajo se comprime lo que haga falta. Vale lo que valga la inclinación de `camera`.
    public static func fromRig(
        camera: RigCamera, side: CameraSide,
        horizonMarginRad: Double = DetectionSpec.bandHorizonMarginDeg * .pi / 180
    ) throws -> BandGeometry {
        let intr = camera.intrinsics
        let horizonte = intr.cy + intr.fy * tan(camera.pose.pitchRad)
        let arriba = max(Int((horizonte - intr.fy * tan(horizonMarginRad)).rounded(.down)), 0)
        let entrada = Double(DetectionSpec.playerInputHeight)
        var corte: Int?
        if Double(intr.height - arriba) * DetectionSpec.playerBandScale > entrada {
            corte = arriba + Int(entrada / 2 / DetectionSpec.playerBandScale)
        }
        return try pack(side: side, nativeWidth: intr.width, rowTop: arriba, rowBottom: intr.height, farSplitRow: corte)
    }

    /// Sin saber la inclinación: tanto ángulo de alto como dan 1152 filas con la ultra, centrado y
    /// reducido lo que haga falta. Con la ultra es la franja de siempre; a 1×, el fotograma entero a
    /// 1024×576, con los jugadores del mismo tamaño que se ven a 0,5×.
    public static func centered(intrinsics: CameraIntrinsics, side: CameraSide) throws -> BandGeometry {
        let entradaW = DetectionSpec.playerInputWidth, entradaH = DetectionSpec.playerInputHeight
        let focalUltra = Double(intrinsics.width) / 2 / tan(RigLens.ultraWideHfovRad / 2)
        let minimo = Double(entradaH) / DetectionSpec.playerBandScale
        let filas = min(max(minimo, minimo * intrinsics.fy / focalUltra), Double(intrinsics.height)).rounded(.down)
        let escala = filas / Double(entradaH)
        let ancho = min(Int((Double(intrinsics.width) / escala).rounded(.down)), entradaW)
        let arriba = ((Double(intrinsics.height) - filas) / 2).rounded(.down)
        let region = try InputRegion(
            dstX: 0, dstY: 0, dstW: ancho, dstH: entradaH,
            srcX: 0, srcY: arriba, srcW: Double(ancho) * escala, srcH: filas
        )
        return BandGeometry(
            side: side, rowTop: Int(arriba), rowBottom: Int(arriba + filas),
            layout: try InputLayout(regions: [region]),
            inputWidth: entradaW, inputHeight: entradaH, farSplitRow: nil
        )
    }

    /// Porte de `_pack`: las filas en la entrada, en una región a ×0,5 o en mosaico.
    private static func pack(
        side: CameraSide, nativeWidth: Int, rowTop: Int, rowBottom: Int, farSplitRow: Int?
    ) throws -> BandGeometry {
        let entradaW = DetectionSpec.playerInputWidth, entradaH = DetectionSpec.playerInputHeight
        let aMedia = DetectionSpec.playerBandScale
        let filas = rowBottom - rowTop
        guard filas > 0 else {
            throw RigError.message("la franja quedó sin filas: [\(rowTop), \(rowBottom))")
        }
        func redondeo(_ v: Double) -> Int { Int(v.rounded(.toNearestOrEven)) }
        let lejos = 1 / aMedia
        guard let corte = farSplitRow, Double(filas) * aMedia > Double(entradaH) else {
            let alto = min(redondeo(Double(filas) * aMedia), entradaH)
            let region = try InputRegion(
                dstX: 0, dstY: 0, dstW: entradaW, dstH: alto,
                srcX: 0, srcY: Double(rowTop), srcW: Double(entradaW) * lejos, srcH: Double(alto) * lejos
            )
            return BandGeometry(
                side: side, rowTop: rowTop, rowBottom: rowTop + Int(Double(alto) * lejos),
                layout: try InputLayout(regions: [region]),
                inputWidth: entradaW, inputHeight: entradaH, farSplitRow: nil
            )
        }
        let altoLejos = min(redondeo(Double(max(corte - rowTop, 1)) * aMedia), entradaH - 1)
        let junta = rowTop + Int(Double(altoLejos) * lejos)
        let filasCerca = rowBottom - junta
        guard filasCerca > 0 else {
            throw RigError.message("el corte del mosaico (\(corte)) no deja parte cercana: [\(rowTop), \(rowBottom))")
        }
        let altoCerca = entradaH - altoLejos
        let cerca = Double(filasCerca) / Double(altoCerca)
        let anchoCerca = min(redondeo(Double(nativeWidth) / cerca), entradaW)
        return BandGeometry(
            side: side, rowTop: rowTop, rowBottom: rowBottom,
            layout: try InputLayout(regions: [
                InputRegion(
                    dstX: 0, dstY: 0, dstW: entradaW, dstH: altoLejos,
                    srcX: 0, srcY: Double(rowTop), srcW: Double(entradaW) * lejos, srcH: Double(altoLejos) * lejos
                ),
                InputRegion(
                    dstX: 0, dstY: altoLejos, dstW: anchoCerca, dstH: altoCerca,
                    srcX: 0, srcY: Double(junta), srcW: Double(anchoCerca) * cerca, srcH: Double(filasCerca)
                ),
            ]),
            inputWidth: entradaW, inputHeight: entradaH, farSplitRow: corte
        )
    }
}
