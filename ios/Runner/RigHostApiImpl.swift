// La mitad nativa del contrato del pipeline (IOS-08).
//
// Fina a propósito: el trabajo vive en ZeroKit (BenchRunner), que se prueba con
// `swift test` en el Mac. Aquí solo se cruza el canal.

import Flutter
import Foundation
import Metal
import RigCore
import RigMedia
import RigNet

/// El gráfico del programa del móvil (IOS-47): uno, a tamaño de programa, que llena
/// Dart por `setOverlay` y lee la composición del maestro.
/// La franja de anuncios del móvil (IOS-48): la llena Dart (o el banco) y la lee la
/// composición del maestro.
enum AdHub {
    static let store: AdStore? = MTLCreateSystemDefaultDevice().map {
        AdStore(device: $0, width: OverlayHub.programWidth, height: OverlaySpec.stripHeight)
    }
    static let rotation: AdRotation? = store.map { AdRotation(store: $0) }

    /// El reloj del enlace de Network, o nil sin él (Multipeer, o sin enlace). Lo pone
    /// `CaptureHostApiImpl.startLink` y lo quita `stopLink`.
    static var clock: RigClock?

    /// El instante del soporte en el maestro: su host más el desfase de su recta. En el
    /// maestro de siempre el desfase es 0; en un promovido (IOS-85) es la recta congelada,
    /// y la franja se pide con el instante del programa, que va en ese reloj (ADR 0023 §4,
    /// enmienda del 2026-10-11).
    static func nowRigMs() -> Int64 {
        let ns = RigLink.hostNowNs()
        return (ns + (clock?.offsetAt(ns: ns) ?? 0)) / 1_000_000
    }

    /// Carga la lista: los anuncios de Documents/ads/<dir> y sus vueltas.
    static func apply(json: String) throws {
        guard let store, let rotation,
              let raiz = try? FileManager.default.url(for: .documentDirectory, in: .userDomainMask,
                                                      appropriateFor: nil, create: true)
                  .appendingPathComponent("ads", isDirectory: true),
              let datos = json.data(using: .utf8),
              let doc = try JSONSerialization.jsonObject(with: datos) as? [String: Any]
        else {
            throw PigeonError(code: "ads", message: "lista de anuncios ilegible", details: nil)
        }
        for ad in doc["ads"] as? [[String: Any]] ?? [] {
            guard let nombre = ad["name"] as? String else { continue }
            let fps = (ad["fps"] as? Int) ?? 30
            if let frames = ad["frames"] as? [String] {
                // El paquete del VPS (IOS-49): un PNG por fotograma, repetidos.
                guard !frames.contains(where: { $0.contains("..") }) else { continue }
                try store.loadFiles(frames.map { raiz.appendingPathComponent($0) }, name: nombre, fps: fps)
            } else if let dir = ad["dir"] as? String, !dir.contains("..") {
                try store.loadDirectory(raiz.appendingPathComponent(dir), name: nombre, fps: fps)
            }
        }
        let slots = try (doc["slots"] as? [[String: Any]] ?? []).compactMap { slot -> AdSlot? in
            guard let nombre = slot["name"] as? String, let clip = store.clip(named: nombre) else { return nil }
            return try AdSlot(ad: clip, loops: (slot["loops"] as? Int) ?? 1)
        }
        rotation.set(playlist: AdPlaylist(slots: slots), atRigMs: nowRigMs())
    }
}

enum OverlayHub {
    static let programWidth = 1920
    static let programHeight = 1080
    static let shared: OverlayStore? = MTLCreateSystemDefaultDevice().flatMap {
        OverlayStore(device: $0, width: programWidth, height: programHeight)
    }
}

/// El vídeo del mando en el programa (IOS-103, ADR 0027): lo pone Dart con `playVideo`,
/// lo toma el programa del maestro antes del codificador y su sonido el AAC del micro.
enum VideoHub {
    static let shared = ProgramVideoHub()
}

/// La repetición al aire (ADR 0034): el anillo del programa del maestro (lo llena RigLinkNW con
/// lo que sale del codificador), la repetición que tapa las cámaras y la capa de encima donde
/// Dart pinta la cortinilla y el rótulo. Una por proceso, como el gráfico.
enum ReplayHub {
    static let shared = ProgramReplayHub(width: OverlayHub.programWidth, height: OverlayHub.programHeight)
    static let top: TopLayerStore? = MTLCreateSystemDefaultDevice().flatMap {
        TopLayerStore(device: $0, width: OverlayHub.programWidth, height: OverlayHub.programHeight)
    }

    /// Por qué no sale una repetición, en palabras del mando.
    static func reason(_ error: Error) -> String {
        switch error as? ProgramReplayHub.ReplayError {
        case .busy?: "ya hay una repetición en marcha"
        case .cancelled?: "se volvió al directo antes de que saliera"
        case .ring(.empty)?: "sin programa no hay repetición: el maestro tiene que estar emitiendo"
        case .ring(.notInMemory)?: "esa jugada ya no está en la memoria del maestro"
        case .ring(.tooShort)?: "de esa jugada queda demasiado poco en la memoria del maestro"
        case let .clip(porque)?: "no se pudo preparar la repetición: \(porque)"
        case nil: "\(error)"
        }
    }

    static func json(_ d: [String: Any]) -> String {
        (try? JSONSerialization.data(withJSONObject: d)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
    }
}

/// La prueba de subida (A-04): una a la vez, y EMITIR la corta.
enum UplinkHub {
    private static let lock = NSLock()
    private static var current: UplinkProbe?

    /// nil si ya hay una en marcha.
    static func begin() -> UplinkProbe? {
        lock.lock(); defer { lock.unlock() }
        guard current == nil else { return nil }
        current = UplinkProbe()
        return current
    }

    static func end() {
        lock.lock(); defer { lock.unlock() }
        current = nil
    }

    static func cancel() {
        lock.lock(); defer { lock.unlock() }
        current?.cancel()
    }

    static func reason(_ error: Error) -> String {
        switch error as? SrtError {
        case .timeout?, .resolve?, .connect?: "unreachable"
        case .rejected?, .invalid?: "rejected"
        default: "broken"
        }
    }
}

final class RigHostApiImpl: NSObject, RigHostApi {
    private let flutter: RigFlutterApi

    init(binaryMessenger: FlutterBinaryMessenger) {
        flutter = RigFlutterApi(binaryMessenger: binaryMessenger)
        super.init()
        RigHostApiSetup.setUp(binaryMessenger: binaryMessenger, api: self)
    }

    func runBench(name: String, paramsJson: String) async throws -> String {
        let flutter = self.flutter
        let informe = try await Task.detached(priority: .userInitiated) {
            let progreso: BenchRunner.Progress = { fraction, detail in
                Task { @MainActor in
                    try? await flutter.onBenchProgress(name: name, fraction: fraction, detail: detail)
                }
            }
            // El banco del enlace vive en el Runner: junta RigNet con el informe.
            if name == "link-bench" {
                return try LinkBench.run(progress: progreso)
            }
            return try BenchRunner.run(name: name, paramsJson: paramsJson) { fraction, detail in
                Task { @MainActor in
                    try? await flutter.onBenchProgress(name: name, fraction: fraction, detail: detail)
                }
            }
        }.value
        return informe.path
    }

    func setOverlay(
        rgba: FlutterStandardTypedData, width: Int64, height: Int64, x: Int64, y: Int64,
        layer: Int64, generation: Int64
    ) throws {
        // ADR 0034: la capa de encima va aparte, sin el apilado del gráfico.
        if Int(layer) == TopLayerStore.layerId {
            ReplayHub.top?.set(
                rgba: [UInt8](rgba.data),
                rect: .init(x: Int(x), y: Int(y), width: Int(width), height: Int(height)),
                generation: Int(generation)
            )
            return
        }
        guard let capa = OverlayLayer(rawValue: Int(layer)) else {
            throw PigeonError(code: "overlay", message: "capa desconocida: \(layer)", details: nil)
        }
        OverlayHub.shared?.set(
            capa, rgba: [UInt8](rgba.data),
            rect: .init(x: Int(x), y: Int(y), width: Int(width), height: Int(height)),
            generation: Int(generation)
        )
    }

    func setBackdropBlur(on: Bool) throws {
        OverlayHub.shared?.backdropBlur = on
    }

    func setAdPlaylist(json: String) throws -> String {
        do {
            try AdHub.apply(json: json)
            return ""
        } catch {
            return "\(error)"
        }
    }

    func thumbnail(name: String) throws -> FlutterStandardTypedData {
        FlutterStandardTypedData(bytes: ThumbHub.shared.jpeg(name) ?? Data())
    }

    // ADR 0033: el encuadre a mano de «Una cámara». La orden ya viene validada por el mando;
    // la geometría (16:9, la lente, el tope de 3×) la pone FramingSpace.
    func cameraOrder(order: CameraOrder) throws -> CameraFraming? {
        FramingHub.shared.apply(kind: order.kind, values: order.values, cut: order.cut)
    }

    func setAdOverride(name: String, loops: Int64) throws {
        let clip = name.isEmpty ? nil : AdHub.store?.clip(named: name)
        AdHub.rotation?.set(override: clip, loops: max(1, Int(loops)), atRigMs: AdHub.nowRigMs())
    }

    // IOS-103: los vídeos del mando. El cero se fija al llegar la orden, como en Dart: lo
    // que tarde en abrirse el fichero sale del margen `leadMs`, no del vídeo.
    func playVideo(id: Int64, path: String, leadMs: Int64) async throws -> String {
        let cero = Double(AdHub.nowRigMs() + leadMs)
        do {
            let jugador = try await ProgramVideoPlayer.open(
                url: URL(fileURLWithPath: path), id: id, startRigMs: cero,
                width: OverlayHub.programWidth, height: OverlayHub.programHeight
            )
            VideoHub.shared.play(jugador)
            return ""
        } catch {
            NSLog("[video] %@ no se puede pasar: %@", (path as NSString).lastPathComponent, "\(error)")
            return "\(error)"
        }
    }

    func stopVideo() throws {
        VideoHub.shared.stop()
    }

    // ADR 0034: la repetición al aire. Los instantes son los del programa: el reloj del soporte
    // del maestro, el mismo de los vídeos.
    func prepareReplay(id: Int64, fromRigMs: Int64, toRigMs: Int64, leadMs: Int64) async throws -> String {
        do {
            let a = try await ReplayHub.shared.prepare(
                id: id, fromRigMs: fromRigMs, toRigMs: toRigMs, leadMs: leadMs, now: { AdHub.nowRigMs() }
            )
            return ReplayHub.json(["from_rig_ms": a.fromRigMs, "to_rig_ms": a.toRigMs, "cut_rig_ms": a.cutRigMs])
        } catch {
            NSLog("[repeticion] %lld no sale: %@", id, "\(error)")
            return ReplayHub.json(["error": ReplayHub.reason(error)])
        }
    }

    func stopReplay(id: Int64, cutRigMs: Int64) throws {
        ReplayHub.shared.stop(id: id, atRigMs: cutRigMs)
    }

    func replayBuffer() throws -> String {
        guard let s = ReplayHub.shared.ring.span else { return "{}" }
        return ReplayHub.json(["oldest_rig_ms": s.oldestRigMs, "newest_rig_ms": s.newestRigMs])
    }

    func calibration() throws -> String {
        RigCalibrator.shared.summary
    }

    // IOS-58: EMITIR en la arquitectura B. La pasada vive con la cámara y el enlace.

    func startProgram(resolution: ProgramResolution, zoom: Double) throws -> String {
        // A-04: la subida, entera para el programa.
        UplinkHub.cancel()
        return ProgramHub.capture?.startProgram(output: Self.output(resolution), zoom: zoom) ?? "sin cámara"
    }

    /// IOS-99: la del contrato de Pigeon, en el tipo de RigCore.
    private static func output(_ resolution: ProgramResolution) -> ProgramOutput {
        switch resolution {
        case .p1080: .hd1080
        case .p720: .hd720
        }
    }

    /// Bloquea un hilo unos segundos, así que va fuera del principal y de los de Swift.
    func measureUplink(resolution: ProgramResolution) async throws -> String {
        let emite = ProgramHub.capture?.programStatus().running ?? false
        guard !emite, let destino = (try? VpsPairingKeychain.load())?.srt, let probe = UplinkHub.begin() else {
            return "{}"
        }
        defer { UplinkHub.end() }
        let videoBps = Self.output(resolution).maximumBps
        let resultado: Result<UplinkCheck?, Error> = await withCheckedContinuation { c in
            DispatchQueue.global(qos: .userInitiated).async {
                c.resume(returning: Result { try probe.run(to: destino, videoBps: videoBps) })
            }
        }
        switch resultado {
        case .success(nil):
            return "{}"
        case let .success(r?):
            NSLog("[subida] %@", "\(r)")
            return ReplayHub.json(["confirmed_bps": r.confirmedBps, "steps_passed": r.stepsPassed,
                                   "resent": r.resent, "rtt_ms": r.rttMs])
        case let .failure(error):
            // Los errores de SRT no llevan la clave.
            NSLog("[subida] %@", "\(error)")
            return ReplayHub.json(["error": UplinkHub.reason(error)])
        }
    }

    func stopProgram() throws {
        ProgramHub.capture?.stopProgramRun()
    }

    func programStatus() throws -> ProgramStatus {
        ProgramHub.capture?.programStatus() ?? SplitBench.idleStatus
    }

    func clearOverlay(layer: Int64) throws {
        if Int(layer) == TopLayerStore.layerId {
            ReplayHub.top?.clear()
            return
        }
        guard let capa = OverlayLayer(rawValue: Int(layer)) else { return }
        OverlayHub.shared?.clear(capa)
    }
}
