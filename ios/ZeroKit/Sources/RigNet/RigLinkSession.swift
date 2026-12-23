// La sesión del enlace sobre LinkTransport (IOS-12, ADR 0023).
//
// Es el RigLink de hoy reescrito sobre el transporte nuevo: mismo contrato hacia
// fuera (estado, sellos de reloj, PTS, color, órdenes), otro cable por debajo. Lo que
// cambia con el ADR:
//   - las preguntas de hora van por MEDIOS (`clock_ping`/`clock_pong`) y solo
//     pregunta el esclavo: un reenvío de TCP falsearía la ida y vuelta;
//   - PTS, color y órdenes van por CONTROL, encapsulando el RigMessage de hoy en
//     tramas `legacy` hasta que cada tipo estrene su payload propio;
//   - todo pasa por el apretón de manos de IOS-16: hello → auth → clave de sesión →
//     tag por trama, con la ventana de 64 en medios.
//
// Sin reloj propio: los plazos entran por la cola que inyecta quien la crea, y los
// tests la sustituyen por una síncrona.

import CryptoKit
import Foundation
import os
import RigCore

public final class RigLinkSession {
    public enum Side: String, Codable, Sendable {
        case left, right
    }

    public enum State: Equatable, Sendable {
        case searching
        case authenticating
        case connected(peer: String)
        case rejected(String)
        /// Dos maestros de partidos distintos (ADR 0023 §7): sin partes ni órdenes, y las
        /// dos pantallas piden elegir.
        case conflict
        case off
    }

    /// El hello, en JSON como manda la decisión 1.
    struct Hello: Codable, Equatable {
        var linkVersion: Int
        var side: String
        var role: String
        var term: Int
        var matchId: String?
        var deviceId: String
        var appVersion: String
        var nonce: String  // 16 B en base64url
        /// «Este móvil dirige» (IOS-80). Opcional: un hello sin él es el de antes.
        var prefersMaster: Bool?
        /// La lente que abrió (ADR 0035, enmienda del 2026-11-04): su zoom en la escala de la app
        /// Cámara y su campo horizontal en rad (sin él, la ultra de `rig.json`). Opcionales.
        var lensZoom: Double?
        var lensHfovRad: Double?
        /// Las geometrías guardadas de este móvil, por nombre de fichero: los dos tienen que coser
        /// con las mismas (ADR 0035, enmienda de la prueba del 2026-11-04). Opcional.
        var rigFiles: [String: String]?

        enum CodingKeys: String, CodingKey {
            case linkVersion = "link_version"
            case side, role, term
            case matchId = "match_id"
            case deviceId = "device_id"
            case appVersion = "app_version"
            case nonce
            case prefersMaster = "prefers_master"
            case lensZoom = "lens_zoom"
            case lensHfovRad = "lens_hfov_rad"
            case rigFiles = "rig_files"
        }
    }

    public static let linkVersion = 1

    /// La ráfaga del reloj: 10 × 250 ms y después cada RIG_CLOCK_STEADY_S (5 s).
    static let clockBurstCount = 10
    static let clockBurstIntervalS = 0.25
    static let clockSteadyIntervalS = 5.0
    static let ptsTimeoutS = 1.5

    public var onState: ((State) -> Void)?
    /// Los cuatro sellos de una pregunta de hora, en ns: `t1` y `t4` en el reloj de host
    /// de este móvil; `t2` y `t3`, en el reloj del soporte del maestro (ADR 0023 §4,
    /// enmienda del 2026-10-11).
    public var onStamps: ((Int64, Int64, Int64, Int64) -> Void)?
    /// Cada estimación nueva del reloj nativo (IOS-13). Solo la emite el esclavo, que
    /// es quien pregunta; la cámara lee `clock` directamente, sin pasar por aquí.
    public var onClockEstimate: ((RigClockEstimate) -> Void)?

    /// El reloj del soporte, alimentado con cada clock_pong. Es seguro entre hilos: la
    /// cámara le pregunta el desfase por fotograma mientras esta cola añade muestras.
    /// Un maestro no lo alimenta: el promovido se queda con la recta de cuando era
    /// esclavo (congelada) y con ella sella y contesta los clock_ping (ADR 0023 §4).
    public let clock = RigClock()
    public var onLook: ((CameraLook) -> Void)?
    public var onCommand: ((RigWireCommand) -> Void)?
    /// De dónde saca el maestro sus PTS y su color cuando el esclavo los pide.
    public var recentPts: (() -> [Int64])?
    public var currentLook: (() -> CameraLook?)?
    /// El reloj de host, inyectable para los tests.
    public var hostNowNs: () -> Int64 = { 0 }

    /// Lo que este móvil dice de sí en el hello (IOS-80). Se fija antes de `start`; por
    /// defecto, lo de antes de los roles: el izquierdo dirige.
    public var claimedRole: RigRole
    public var term = 0
    public var matchId: String?
    public var prefersMaster: Bool
    /// La lente que abrió este móvil, para el `hello` (ADR 0035, enmienda del 2026-11-04). Se pone
    /// antes de enlazar: la cámara se configura antes que el enlace.
    public var localLens: RigLens?
    /// La que dijo el otro en su `hello`; nil si no lo dijo (un móvil de antes) o sin enlace.
    public private(set) var peerLens: RigLens?

    /// El rol que salió de la negociación al conectar, con su term y partido. Hasta
    /// entonces, el reclamado.
    public private(set) var rigRole: RigRole
    public var isMaster: Bool { rigRole == .master }

    /// Cada negociación resuelta: rol, term y partido con los que sigue este móvil.
    public var onRole: ((RigRole, Int, String?) -> Void)?

    // MARK: - El render repartido (IOS-52, ADR 0023 §5)

    /// El esclavo recibe las últimas vistas del maestro (VIEW_HISTORY), de la más vieja
    /// a la más nueva.
    public var onViews: (([ViewCommand]) -> Void)?
    /// El maestro recibe una parte, con su hora de llegada en el reloj de host (ns).
    public var onPart: ((PartPacket, Int64) -> Void)?
    /// El maestro sabe que el esclavo no pinta nada en ese instante.
    public var onNoPart: ((NoPartPacket) -> Void)?
    /// El esclavo debe forzar un IDR: el maestro tiene un hueco en `part_seq`.
    public var onIdrRequest: ((UInt32) -> Void)?
    // MARK: - El latido (IOS-81, ADR 0023 §6)

    /// La salud del otro: arriba solo si se oye en los dos sentidos.
    public let health = PeerHealth()
    /// Cada cambio de salud del otro (en la cola de la sesión).
    public var onPeerState: ((PeerState) -> Void)?
    /// Lo que este móvil cuenta de sí en su latido. El nivel de la escalera, desde otro
    /// hilo, con `setLadderLevel`.
    public var ladderLevel: UInt8 = 0
    /// El nivel de la escalera del otro, de su latido (IOS-06): con el primer latido de
    /// cada sesión y cada vez que cambia, en la cola de la sesión.
    public var onPeerLadder: ((UInt8) -> Void)?
    private var peerLadderHeard: UInt8?
    /// El esclavo recibe la cadencia común que fija el maestro (IOS-25): `command` con
    /// `kind: cadence`.
    public var onCadence: ((CadenceCommand) -> Void)?
    public var cameraOk = true
    public var recording = false
    public var sendingParts = false
    private var lastHeardMediaSeq: UInt32 = 0
    private var heartbeatTimer: DispatchSourceTimer?

    /// El esclavo recibe la pizarra del maestro (IOS-82): el JSON de la réplica.
    public var onReplica: ((Data) -> Void)?

    /// El maestro recibe las detecciones del esclavo de un instante de la rejilla
    /// (IOS-73): instante, ms de inferencia y cajas nativas.
    public var onDetections: ((Int64, Double, [PlayerDetection]) -> Void)?
    /// El maestro recibe la miniatura JPEG de la cámara del esclavo (IOS-64).
    public var onThumb: ((Data) -> Void)?
    /// El maestro recibe la media BGR del solape del esclavo (IOS-38).
    public var onColorMeans: (([Double]) -> Void)?
    /// El esclavo debe guardar los fotogramas de estos instantes para calibrar (IOS-70).
    public var onCalibrationCapture: (([Int64]) -> Void)?
    /// El `rig.json` nuevo que manda el maestro tras «Calibrar cosido» (ADR 0035).
    public var onRigFile: ((String) -> Void)?
    /// Las geometrías que este móvil dice en su `hello`, por nombre de fichero.
    public var localRigFiles: (() -> [String: String])?
    /// Una geometría del otro que hay que guardar: fichero y contenido, antes de `connected`.
    public var onRigFileNamed: ((String, String) -> Void)?
    /// El maestro manda sus credenciales del VPS para las fotos de calibración: el esclavo no
    /// necesita QR propio. Llega antes que `onCalibrationCapture`.
    public var onCalibrationCredentials: ((String) -> Void)?
    /// El esclavo no pudo subir sus fotos: el maestro lo dice en el mando y deja de esperar.
    public var onCalibrationProblem: ((String) -> Void)?

    /// El QR Soporte del VPS de este móvil, que el maestro manda al enlazar (IOS-97).
    public var localCredentials: (() -> String?)?
    /// El esclavo recibe el QR Soporte del maestro, ya abierto.
    public var onCredentials: ((String) -> Void)?

    public private(set) var state: State = .off {
        didSet { if oldValue != state { onState?(state) } }
    }

    private let transport: LinkTransport
    private let secret: Data
    private let side: Side
    private let deviceId: String
    private let appVersion: String
    private let queue: DispatchQueue
    private let log = Logger(subsystem: "io.footballai.zero", category: "link-session")

    private var myHelloBytes = Data()
    private var theirHelloBytes = Data()
    private var theirHello: Hello?
    private var myNonce = Data()
    private var sessionKey: CryptoSessionKey?
    private var sealKey: CryptoSessionKey?
    private var sessionId: UInt32 = 0
    private var seqControl: UInt32 = 0
    private var seqMedia: UInt32 = 0
    private var replay = ReplayWindow()
    private var pingGeneration = 0
    private var sentPings = 0
    private var pendingPts: [(deadline: Date, completion: ([Int64]) -> Void)] = []

    public init(
        transport: LinkTransport,
        secret: Data,
        side: Side,
        deviceId: String,
        appVersion: String,
        queue: DispatchQueue = DispatchQueue(label: "io.footballai.zero.link-session")
    ) {
        self.transport = transport
        self.secret = secret
        self.side = side
        self.deviceId = deviceId
        self.appVersion = appVersion
        self.queue = queue
        claimedRole = side == .left ? .master : .slave
        prefersMaster = side == .left
        rigRole = side == .left ? .master : .slave
        transport.onFrame = { [weak self] frame, channel in
            self?.queue.async { self?.handle(frame: frame, on: channel) }
        }
        transport.onState = { [weak self] estado in
            self?.queue.async { self?.transportChanged(estado) }
        }
        health.onChange = { [weak self] e in self?.onPeerState?(e) }
    }

    // MARK: - Ciclo de vida

    public func start() {
        queue.async { [self] in
            // Sin par todavía, el móvil actúa ya con su rol (ADR 0023 §7): si no trae
            // partido, decide la preferencia. Así el maestro que arranca solo compone,
            // pinta el gráfico y sirve el mando sin esperar al esclavo (IOS-84). Al
            // conectar, la negociación puede cambiarlo.
            if claimedRole == .slave, matchId == nil, prefersMaster { claimedRole = .master }
            rigRole = claimedRole
            onRole?(rigRole, term, matchId)
            state = .searching
            transport.start()
            startHeartbeat()
        }
    }

    /// «Una cámara (sin pareja)» (2026-10-15, `RigLinkSession.alone`): dirige desde ya, sin
    /// abrir el transporte, sin latido y sin buscar a nadie. El estado se queda en `.off`:
    /// las vistas, las partes y las órdenes no salen, porque nunca hay sesión conectada.
    public func startAlone() {
        queue.async { [self] in
            claimedRole = .master
            rigRole = .master
            onRole?(rigRole, term, matchId)
        }
    }

    private func startHeartbeat() {
        heartbeatTimer?.cancel()
        let t = DispatchSource.makeTimerSource(queue: queue)
        let periodo = 1.0 / LinkConstants.heartbeatHz
        t.schedule(deadline: .now() + periodo, repeating: periodo, leeway: .milliseconds(5))
        t.setEventHandler { [weak self] in self?.heartbeat() }
        heartbeatTimer = t
        t.resume()
    }

    /// Un latido: se manda (si hay sesión) y se mira cómo está el otro.
    private func heartbeat() {
        let ahora = hostNowNs() / 1_000_000
        if case .connected = state {
            seqMedia &+= 1
            let hb = Heartbeat(
                isMaster: isMaster, term: UInt32(clamping: term), ladderLevel: ladderLevel, cameraOk: cameraOk,
                recording: recording, sendingParts: sendingParts, lastHeardSeq: lastHeardMediaSeq
            )
            send(type: .heartbeat, payload: hb.encode(), seq: seqMedia, channel: .media)
        }
        health.tick(nowMs: ahora)
    }

    /// «Este móvil dirige», confirmado por el operador (IOS-85, la parte que no necesita el
    /// VPS; ADR 0023 §8): el esclavo toma el mando con `term + 1`. Cuando vuelva el maestro
    /// de antes, la negociación por term lo deja de esclavo. El llamante guarda el term en
    /// disco antes de anunciarlo (ADR 0023 §7). Devuelve el term nuevo, o nil si ya dirigía.
    public func forceMaster(completion: ((Int?) -> Void)? = nil) {
        queue.async { [self] in
            guard !isMaster else {
                completion?(nil)
                return
            }
            term = max(term, 0) + 1
            claimedRole = .master
            rigRole = .master
            onRole?(.master, term, matchId)
            completion?(term)
        }
    }

    public func stop() {
        queue.async { [self] in
            heartbeatTimer?.cancel()
            heartbeatTimer = nil
            health.controlClosed()
            pingGeneration += 1
            transport.stop()
            resetSession()
            state = .off
        }
    }

    private func resetSession() {
        peerLadderHeard = nil
        sessionKey = nil
        sealKey = nil
        sessionId = 0
        seqControl = 0
        seqMedia = 0
        replay = ReplayWindow()
        theirHello = nil
        theirHelloBytes = Data()
    }

    private func transportChanged(_ estado: LinkTransportState) {
        switch estado {
        case .connected:
            sendHello()
        case .listening, .connecting:
            health.controlClosed()
            resetSession()
            if state != .off { state = .searching }
        case .failed, .idle:
            health.controlClosed()
            resetSession()
        }
    }

    // MARK: - El apretón de manos

    private func sendHello() {
        myNonce = Data((0..<16).map { _ in UInt8.random(in: 0...255) })
        let hello = Hello(
            linkVersion: Self.linkVersion,
            side: side.rawValue,
            role: claimedRole.rawValue,
            term: term,
            matchId: matchId,
            deviceId: deviceId,
            appVersion: appVersion,
            nonce: myNonce.base64EncodedString(),
            prefersMaster: prefersMaster,
            lensZoom: localLens?.zoom,
            lensHfovRad: localLens?.hfovRad,
            rigFiles: localRigFiles?()
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        myHelloBytes = (try? encoder.encode(hello)) ?? Data()
        state = .authenticating
        send(type: .hello, payload: myHelloBytes, preSession: true)
    }

    private func handleHello(_ frame: LinkFrame) {
        guard let hello = try? JSONDecoder().decode(Hello.self, from: frame.payload) else {
            return reject("hello ilegible")
        }
        guard hello.linkVersion == Self.linkVersion else {
            return reject("versiones distintas (\(hello.linkVersion) y \(Self.linkVersion))")
        }
        guard hello.side != side.rawValue else {
            return reject("los dos dicen \(side.rawValue): invierte un lado")
        }
        theirHello = hello
        theirHelloBytes = frame.payload
        peerLens = hello.lensZoom.map { RigLens(zoom: $0, hfovRad: hello.lensHfovRad) }
        let mac = LinkAuth.authMac(secret: secret, myHello: myHelloBytes, theirHello: theirHelloBytes)
        send(type: .auth, payload: mac, preSession: true)
    }

    private func handleAuth(_ frame: LinkFrame) {
        guard let hello = theirHello else { return reject("auth antes del hello") }
        guard LinkAuth.verifyAuth(
            secret: secret, mac: frame.payload,
            theirHello: theirHelloBytes, myHello: myHelloBytes
        ) else {
            return reject("secreto distinto: empareja de nuevo")
        }
        guard let suNonce = Data(base64Encoded: hello.nonce) else {
            return reject("nonce ilegible")
        }
        let (nonceIzq, nonceDer) = side == .left ? (myNonce, suNonce) : (suNonce, myNonce)
        let key = LinkAuth.sessionKey(secret: secret, nonceLeft: nonceIzq, nonceRight: nonceDer)
        sessionKey = CryptoSessionKey(key: key)
        sessionId = LinkAuth.sessionId(key: key)
        let suyo = RoleClaim(
            side: hello.side == "left" ? .left : .right,
            role: RigRole(rawValue: hello.role) ?? .slave,
            term: hello.term,
            matchId: hello.matchId,
            prefersMaster: hello.prefersMaster ?? (hello.side == "left")
        )
        let mio = RoleClaim(
            side: side == .left ? .left : .right, role: claimedRole, term: term,
            matchId: matchId, prefersMaster: prefersMaster
        )
        switch RoleNegotiation.negotiate(mine: mio, theirs: suyo) {
        case .conflict:
            log.error("enlace en conflicto: dos maestros de partidos distintos")
            state = .conflict
            return
        case let .resolved(rol, nuevoTerm, partido, error):
            if let error { log.error("\(error)") }
            rigRole = rol
            term = nuevoTerm
            matchId = partido
            onRole?(rol, nuevoTerm, partido)
        }
        adoptRigFiles(hello.rigFiles)
        state = .connected(peer: hello.deviceId)
        sealKey = CryptoSessionKey(key: LinkAuth.sealKey(secret: secret, nonceLeft: nonceIzq, nonceRight: nonceDer))
        // El maestro del reloj es el maestro del soporte: pregunta el esclavo.
        if isMaster {
            sendCredentials()
        } else {
            startPinging()
        }
    }

    /// El QR Soporte, sellado con AES-GCM (ADR 0023 §3): nunca en claro por el cable.
    private func sendCredentials() {
        guard let texto = localCredentials?(), !texto.isEmpty, let sealKey,
              let sellado = try? AES.GCM.seal(Data(texto.utf8), using: sealKey.key).combined
        else { return }
        send(type: .credentials, payload: sellado, seq: nextControlSeq())
    }

    /// Los dos cosen con la misma geometría: manda la del maestro y, de lo que el maestro no
    /// tiene, la del esclavo.
    private func adoptRigFiles(_ suyas: [String: String]?) {
        guard let suyas else { return }
        let mias = localRigFiles?() ?? [:]
        for (nombre, texto) in suyas.sorted(by: { $0.key < $1.key }) where texto != mias[nombre] {
            if !isMaster || mias[nombre] == nil { onRigFileNamed?(nombre, texto) }
        }
    }

    private func reject(_ motivo: String) {
        log.error("enlace rechazado: \(motivo)")
        resetSession()
        state = .rejected(motivo)
    }

    // MARK: - El reloj (solo pregunta el esclavo, por medios)

    private func startPinging() {
        pingGeneration += 1
        sentPings = 0
        schedulePing(generation: pingGeneration, after: 0)
    }

    private func schedulePing(generation: Int, after delay: TimeInterval) {
        queue.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, generation == self.pingGeneration,
                  case .connected = self.state
            else {
                return
            }
            self.seqMedia &+= 1
            let seq = self.seqMedia
            // El sello, lo más pegado posible al envío. Viaja en el payload y vuelve en el
            // pong: no se guarda (un diccionario por seq que nadie leía crecía sin poda).
            let t1 = self.hostNowNs()
            var payload = Data()
            payload.appendBigEndian(t1)
            self.send(type: .clockPing, payload: payload, seq: seq, channel: .media)
            self.sentPings += 1
            let siguiente = self.sentPings < Self.clockBurstCount
                ? Self.clockBurstIntervalS
                : Self.clockSteadyIntervalS
            self.schedulePing(generation: generation, after: siguiente)
        }
    }

    // MARK: - PTS, color y órdenes (por control)

    /// Los PTS recientes del maestro, o vacío si no contesta a tiempo.
    public func masterRecentPts(completion: @escaping ([Int64]) -> Void) {
        queue.async { [self] in
            guard case .connected = state else { return completion([]) }
            pendingPts.append((Date().addingTimeInterval(Self.ptsTimeoutS), completion))
            sendLegacy(.ptsRequest(seq: nextControlSeq()))
            queue.asyncAfter(deadline: .now() + Self.ptsTimeoutS) { [weak self] in
                self?.expirePendingPts()
            }
        }
    }

    private func expirePendingPts() {
        let ahora = Date()
        let vencidas = pendingPts.filter { $0.deadline <= ahora }
        pendingPts.removeAll { $0.deadline <= ahora }
        vencidas.forEach { $0.completion([]) }
    }

    /// El maestro manda una orden. El esclavo nunca manda: dos móviles mandándose el
    /// uno al otro se quedarían en un bucle.
    public func send(command: RigWireCommand) {
        queue.async { [self] in
            guard isMaster, case .connected = state else { return }
            sendLegacy(.command(seq: nextControlSeq(), command: command))
        }
    }

    public func publish(look: CameraLook) {
        queue.async { [self] in
            guard isMaster, case .connected = state else { return }
            sendLegacy(.look(seq: nextControlSeq(), look: look))
        }
    }

    /// El maestro manda las últimas vistas (las del director, IOS-42/IOS-73).
    public func send(views: [ViewCommand]) {
        queue.async { [self] in
            guard isMaster, case .connected = state else { return }
            seqMedia &+= 1
            send(type: .view, payload: ViewWire.encodeHistory(views), seq: seqMedia, channel: .media)
        }
    }

    /// El esclavo manda su parte codificada (IOS-43).
    public func send(part: PartPacket) {
        queue.async { [self] in
            guard !isMaster, case .connected = state else { return }
            seqMedia &+= 1
            let trama = part.frame()
            send(type: .part, payload: trama.payload, seq: seqMedia, channel: .media,
                 flags: trama.flags, rigMs: trama.rigMs)
        }
    }

    /// El esclavo dice que esta vista no necesita su lado.
    public func send(noPart: NoPartPacket) {
        queue.async { [self] in
            guard !isMaster, case .connected = state else { return }
            seqMedia &+= 1
            let trama = noPart.frame()
            send(type: .noPart, payload: trama.payload, seq: seqMedia, channel: .media, rigMs: trama.rigMs)
        }
    }

    /// El maestro manda la pizarra (IOS-82), por control: ≤64 KiB de JSON, sin secretos.
    public func send(replica json: Data) {
        queue.async { [self] in
            guard isMaster, case .connected = state, json.count <= 64 * 1024 else { return }
            send(type: .replica, payload: json, seq: nextControlSeq())
        }
    }

    /// El esclavo manda sus detecciones del instante `targetRigMs` (IOS-25/73), por medios.
    public func send(detections: [PlayerDetection], targetRigMs: Int64, inferMs: Double) {
        queue.async { [self] in
            guard !isMaster, case .connected = state else { return }
            seqMedia &+= 1
            let payload = DetectionsPayload.encode(
                inferMs: UInt16(clamping: Int(inferMs.rounded())), detections: detections.map(WireDetection.init)
            )
            send(type: .detections, payload: payload, seq: seqMedia, channel: .media,
                 rigMs: UInt64(max(0, targetRigMs)))
        }
    }

    /// El esclavo manda la miniatura de su cámara (IOS-64), a 1 Hz, por control: ~30 KB
    /// que no pueden llegar a trozos.
    public func send(thumb jpeg: Data) {
        queue.async { [self] in
            guard !isMaster, case .connected = state, jpeg.count <= LinkConstants.maxFrameB else { return }
            send(type: .thumb, payload: jpeg, seq: nextControlSeq())
        }
    }

    /// El esclavo manda la media BGR de su solape (IOS-38), a 0,5 Hz.
    public func send(colorMeans bgr: [Double]) {
        queue.async { [self] in
            guard !isMaster, case .connected = state else { return }
            seqMedia &+= 1
            send(type: .colorMeans, payload: ColorMeansWire.encode(bgr: bgr), seq: seqMedia, channel: .media)
        }
    }

    /// El maestro pide al esclavo los fotogramas de estos instantes (IOS-70): `command`
    /// por control, en JSON, con `kind: calibration_capture` (ADR 0023 §1).
    /// `credentials`: lo que necesita para subir sus fotos, cifrado con la clave de la sesión.
    public func send(calibrationCapture targets: [Int64], credentials: String? = nil) {
        queue.async { [self] in
            guard isMaster, case .connected = state else { return }
            var cuerpo: [String: Any] = ["kind": Self.calibrationCaptureKind, "targets": targets]
            if let credentials, let clave = sessionKey?.key,
               let sellado = try? AES.GCM.seal(Data(credentials.utf8), using: clave).combined {
                cuerpo["vps"] = sellado.base64EncodedString()
            }
            guard let payload = try? JSONSerialization.data(withJSONObject: cuerpo) else { return }
            send(type: .command, payload: payload, seq: nextControlSeq())
        }
    }

    /// El esclavo avisa de que no pudo subir sus fotos de calibración.
    public func send(calibrationProblem motivo: String) {
        queue.async { [self] in
            guard !isMaster, case .connected = state,
                  let payload = try? JSONSerialization.data(withJSONObject: [
                      "kind": Self.calibrationProblemKind, "detail": motivo,
                  ])
            else { return }
            send(type: .command, payload: payload, seq: nextControlSeq())
        }
    }

    static let calibrationProblemKind = "calibration_problem"

    static let calibrationCaptureKind = "calibration_capture"

    /// El maestro reparte el `rig.json` recién calibrado (ADR 0035): `command` por control, en
    /// JSON, con `kind: rig_file`. Cabe de sobra: son unos cientos de bytes.
    public func send(rigFile text: String) {
        queue.async { [self] in
            guard isMaster, case .connected = state,
                  let payload = try? JSONSerialization.data(withJSONObject: ["kind": Self.rigFileKind, "text": text])
            else { return }
            send(type: .command, payload: payload, seq: nextControlSeq())
        }
    }

    static let rigFileKind = "rig_file"

    /// El maestro fija la cadencia común de detección (IOS-25, ADR 0023 §5): `command` por
    /// control, en JSON, con `kind: cadence`. El esclavo no la manda.
    public func send(cadence: CadenceCommand) {
        queue.async { [self] in
            guard isMaster, case .connected = state,
                  let payload = try? JSONSerialization.data(withJSONObject: cadence.json, options: [.sortedKeys])
            else { return }
            send(type: .command, payload: payload, seq: nextControlSeq())
        }
    }

    /// El nivel de la escalera que cuenta el latido (IOS-06), desde cualquier hilo.
    public func setLadderLevel(_ nivel: UInt8) {
        queue.async { [self] in ladderLevel = nivel }
    }

    /// El maestro pide un IDR, por control, con el part_seq del hueco.
    public func requestIdr(partSeq: UInt32) {
        queue.async { [self] in
            guard isMaster, case .connected = state else { return }
            send(type: .idrRequest, payload: IdrRequestWire.encode(partSeq: partSeq), seq: nextControlSeq())
        }
    }

    // MARK: - Recepción

    private func handle(frame: LinkFrame, on channel: LinkChannel) {
        let llegada = hostNowNs()
        switch frame.type {
        case .hello:
            return handleHello(frame)
        case .auth:
            return handleAuth(frame)
        default:
            break
        }
        // Del apretón para abajo, todo va firmado y con la sesión puesta.
        guard let sessionKey, frame.session == sessionId,
              LinkAuth.verifyTag(key: sessionKey.key, frame: frame)
        else {
            return
        }
        if channel == .media, !replay.accept(frame.seq) {
            return
        }
        if channel == .media {
            lastHeardMediaSeq = frame.seq
        }
        switch frame.type {
        case .clockPing:
            guard isMaster else { return }
            var reader = BigEndianReader(data: frame.payload)
            guard let t1 = reader.read(Int64.self) else { return }
            // t2 y t3 van en el reloj del soporte, no en el host crudo (ADR 0023 §4,
            // enmienda del 2026-10-11). Un maestro de siempre no tiene muestras y su
            // desfase es 0: no cambia nada. Un promovido sella con su host más la recta que
            // congeló al promoverse; si contestara con el host crudo, el maestro de antes,
            // al volver de esclavo, se sincronizaría a ese host y no al soporte.
            var payload = Data()
            payload.appendBigEndian(t1)
            payload.appendBigEndian(clock.toRigTimeNs(llegada))      // t2
            payload.appendBigEndian(clock.toRigTimeNs(hostNowNs()))  // t3
            seqMedia &+= 1
            send(type: .clockPong, payload: payload, seq: seqMedia, channel: .media)
        case .clockPong:
            guard !isMaster else { return }
            var reader = BigEndianReader(data: frame.payload)
            guard let t1 = reader.read(Int64.self),
                  let t2 = reader.read(Int64.self),
                  let t3 = reader.read(Int64.self)
            else {
                return
            }
            onStamps?(t1, t2, t3, llegada)
            clock.add(solveClockSample(t1: t1, t2: t2, t3: t3, t4: llegada))
            if let estimate = clock.estimate {
                onClockEstimate?(estimate)
            }
        case .legacy:
            handleLegacy(frame.payload)
        case .view:
            guard !isMaster, let vistas = ViewWire.decodeHistory(frame.payload) else { return }
            onViews?(vistas)
        case .part:
            guard isMaster, let parte = PartPacket.decode(frame) else { return }
            onPart?(parte, llegada)
        case .noPart:
            guard isMaster, let nada = NoPartPacket.decode(frame) else { return }
            onNoPart?(nada)
        case .idrRequest:
            guard !isMaster, let seq = IdrRequestWire.decode(frame.payload) else { return }
            onIdrRequest?(seq)
        case .replica:
            guard !isMaster, !frame.payload.isEmpty else { return }
            onReplica?(frame.payload)
        case .credentials:
            guard !isMaster, let sealKey,
                  let caja = try? AES.GCM.SealedBox(combined: frame.payload),
                  let claro = try? AES.GCM.open(caja, using: sealKey.key)
            else { return }
            onCredentials?(String(decoding: claro, as: UTF8.self))
        case .heartbeat:
            guard let hb = Heartbeat.decode(frame.payload) else { return }
            health.heard(hb, nowMs: llegada / 1_000_000)
            if hb.ladderLevel != peerLadderHeard {
                peerLadderHeard = hb.ladderLevel
                onPeerLadder?(hb.ladderLevel)
            }
        case .detections:
            guard isMaster, let (ms, cajas) = DetectionsPayload.decode(frame.payload) else { return }
            onDetections?(Int64(frame.rigMs), Double(ms), cajas.compactMap(\.detection))
        case .thumb:
            guard isMaster, !frame.payload.isEmpty else { return }
            onThumb?(frame.payload)
        case .colorMeans:
            guard isMaster, let bgr = ColorMeansWire.decode(frame.payload) else { return }
            onColorMeans?(bgr)
        case .command:
            guard let orden = try? JSONSerialization.jsonObject(with: frame.payload) as? [String: Any] else { return }
            // Del esclavo al maestro solo sube esto.
            if isMaster {
                if orden["kind"] as? String == Self.calibrationProblemKind, let motivo = orden["detail"] as? String {
                    onCalibrationProblem?(motivo)
                }
                return
            }
            switch orden["kind"] as? String {
            case Self.calibrationCaptureKind:
                guard let destinos = orden["targets"] as? [NSNumber] else { return }
                if let sellado = (orden["vps"] as? String).flatMap({ Data(base64Encoded: $0) }),
                   let caja = try? AES.GCM.SealedBox(combined: sellado),
                   let claro = try? AES.GCM.open(caja, using: sessionKey.key),
                   let texto = String(data: claro, encoding: .utf8) {
                    onCalibrationCredentials?(texto)
                }
                onCalibrationCapture?(destinos.map(\.int64Value))
            case Self.rigFileKind:
                guard let texto = orden["text"] as? String else { return }
                onRigFile?(texto)
            case CadenceCommand.kind:
                guard let cadencia = CadenceCommand(json: orden) else { return }
                onCadence?(cadencia)
            default:
                break
            }
        default:
            break
        }
    }

    private func handleLegacy(_ payload: Data) {
        guard let mensaje = RigMessage.decode(payload) else { return }
        switch mensaje {
        case let .ptsRequest(seq):
            guard isMaster else { return }
            sendLegacy(.ptsReply(seq: seq, pts: recentPts?() ?? []))
        case let .ptsReply(_, pts):
            let pendientes = pendingPts
            pendingPts.removeAll()
            pendientes.forEach { $0.completion(pts) }
        case let .lookRequest(seq):
            guard isMaster, let look = currentLook?() else { return }
            sendLegacy(.look(seq: seq, look: look))
        case let .look(_, look):
            guard !isMaster else { return }
            onLook?(look)
        case let .command(_, command):
            guard !isMaster else { return }
            onCommand?(command)
        case .ping, .pong:
            break  // el reloj va por clock_ping/clock_pong, no por legacy
        }
    }

    // MARK: - Envío

    private func nextControlSeq() -> UInt32 {
        seqControl &+= 1
        return seqControl
    }

    private func sendLegacy(_ mensaje: RigMessage) {
        send(type: .legacy, payload: mensaje.encode(), seq: nextControlSeq(), channel: .control)
    }

    private func send(
        type: LinkFrameType,
        payload: Data,
        seq: UInt32 = 0,
        channel: LinkChannel = .control,
        preSession: Bool = false,
        flags: LinkFrame.Flags = [],
        rigMs: UInt64 = 0
    ) {
        var frame = LinkFrame(
            type: type,
            flags: flags,
            session: preSession ? 0 : sessionId,
            seq: seq,
            rigMs: rigMs,
            payload: payload,
            tag: Data()
        )
        if !preSession {
            guard let sessionKey else { return }
            frame.tag = LinkAuth.tag(key: sessionKey.key, frame: frame)
        }
        if channel == .media {
            health.sent(seq: seq, nowMs: hostNowNs() / 1_000_000)
        }
        transport.send(frame, on: channel)
    }
}

/// La clave vive envuelta para no exponer CryptoKit en la firma pública.
struct CryptoSessionKey {
    let key: SymmetricKey
}
