#if os(macOS)
import CoreGraphics
import CoreML
import CoreVideo
import ImageIO
import XCTest

@testable import RigCore
@testable import RigMedia

/// El detector que va dentro de la app (IOS-134): la misma carpeta `Runner/Models` que se copia a
/// la app, contra una foto de fútbol y las cajas que torch vio en ella. La foto y las cajas salen de
/// la entrega (`caso.jpg` y `caso.json`, ML-35). Si el modelo, su ficha y el decodificador no
/// cuadran no hay ningún error: la cámara deja de seguir el juego y ya está.
final class BundledModelsTests: XCTestCase {
    private struct Caso: Decodable {
        let foto: String
        /// `[x1, y1, x2, y2, confianza]` en píxeles de la entrada.
        let cajas: [[Double]]
    }

    /// ios/ZeroKit/Tests/RigMediaTests/este fichero → ios/Runner/Models.
    private var carpeta: URL {
        var ios = URL(fileURLWithPath: #filePath)
        for _ in 0..<4 { ios.deleteLastPathComponent() }
        return ios.appendingPathComponent("Runner/Models", isDirectory: true)
    }

    private func fixture(_ nombre: String, _ tipo: String) throws -> URL {
        try XCTUnwrap(Bundle.module.url(forResource: "Fixtures/jugadores/\(nombre)", withExtension: tipo))
    }

    /// Los píxeles del JPEG tal cual, sin pasar por otro espacio de color.
    private func entrada(_ url: URL) throws -> CVPixelBuffer {
        let fuente = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
        let foto = try XCTUnwrap(CGImageSourceCreateImageAtIndex(fuente, 0, nil))
        var b: CVPixelBuffer?
        CVPixelBufferCreate(nil, foto.width, foto.height, kCVPixelFormatType_32BGRA, nil, &b)
        let buf = try XCTUnwrap(b)
        CVPixelBufferLockBaseAddress(buf, [])
        defer { CVPixelBufferUnlockBaseAddress(buf, []) }
        let lienzo = try XCTUnwrap(CGContext(
            data: CVPixelBufferGetBaseAddress(buf), width: foto.width, height: foto.height, bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buf), space: try XCTUnwrap(foto.colorSpace),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ))
        lienzo.draw(foto, in: CGRect(x: 0, y: 0, width: foto.width, height: foto.height))
        return buf
    }

    private func iou(_ a: [Double], _ b: PlayerDetection) -> Double {
        let w = min(a[2], b.x2) - max(a[0], b.x1), h = min(a[3], b.y2) - max(a[1], b.y1)
        guard w > 0, h > 0 else { return 0 }
        let area = (a[2] - a[0]) * (a[3] - a[1]) + (b.x2 - b.x1) * (b.y2 - b.y1) - w * h
        return w * h / area
    }

    func testElDetectorDeLaAppVeLoMismoQueElDelEntrenamiento() async throws {
        let (url, ficha) = try XCTUnwrap(try BundledModels(folder: carpeta).players, "la app iría sin detector")
        let runner = try await CoreMLRunner.load(url: url, entry: ficha, computeUnits: .cpuOnly)
        let foto = try entrada(try fixture("caso", "jpg"))
        let (ancho, alto) = (ficha.input.shape[3], ficha.input.shape[2])
        XCTAssertEqual([CVPixelBufferGetWidth(foto), CVPixelBufferGetHeight(foto)], [ancho, alto])

        let hecho = expectation(description: "predicción")
        nonisolated(unsafe) var salida: CoreMLRunner.Output?
        let proveedor = try MLDictionaryFeatureProvider(dictionary: [ficha.input.name: MLFeatureValue(pixelBuffer: foto)])
        runner.submit(proveedor, lane: .players) { salida = try? $0.get(); hecho.fulfill() }
        await fulfillment(of: [hecho], timeout: 60)

        func planos(_ papel: String) throws -> [[[Float]]] {
            CoreMLPlayerDetector.planes(try XCTUnwrap(salida?.arrays[try XCTUnwrap(ficha.output(meaning: papel)).name]))
        }
        let decodificador = try PlayerDecoder(
            classNames: ficha.classes, postprocess: .heatmap, boxFormat: .heatmapStride, heatmapStride: ficha.heatmapStride
        )
        // La foto es la entrada entera: un píxel nativo por píxel.
        let entera = try InputLayout(regions: [InputRegion(
            dstX: 0, dstY: 0, dstW: ancho, dstH: alto, srcX: 0, srcY: 0, srcW: Double(ancho), srcH: Double(alto)
        )])
        let vistas = try decodificador.decodeHeatmap(
            heatmap: try planos("heatmap"), offset: try planos("offset"), size: try planos("size"), layout: entera
        )

        let caso = try JSONDecoder().decode(Caso.self, from: Data(contentsOf: try fixture("caso", "json")))
        XCTAssertGreaterThan(caso.cajas.count, 3, "una foto casi vacía no prueba nada")
        XCTAssertEqual(Set(vistas.map(\.playerClass)), [.player], "v0 no distingue porteros ni árbitros")
        // Aquí el modelo va en fp16 y el JPEG lo abre otro lector: cerca del umbral una caja puede entrar
        // o salir, y dos personas pegadas, al fondo, pueden quedar en una. Se piden nueve de cada diez.
        let umbral = DetectionSpec.playerConfThreshold + 0.05
        let suyas = caso.cajas.filter { $0[4] >= umbral }, mias = vistas.filter { $0.score >= umbral }
        let faltan = suyas.filter { caja in !vistas.contains { iou(caja, $0) > 0.8 } }
        let sobran = mias.filter { v in !caso.cajas.contains { iou($0, v) > 0.8 } }
        XCTAssertLessThanOrEqual(faltan.count * 10, suyas.count, "faltan \(faltan)")
        XCTAssertLessThanOrEqual(sobran.count * 10, mias.count, "sobran \(sobran)")
    }
}
#endif
