// Dar de alta los dos iPhone acercándolos (2026-12-21), como los AirPods: los dos abren esta
// hoja, se buscan solos, el círculo se cierra con la distancia y, juntos, los dos vibran y
// enseñan el mismo código. Con un toque en cada uno, quedan dados de alta.
//
// Aquí solo están la radio y la pantalla. Quién se fía de quién y cómo viaja el secreto lo
// decide ProximityEnrollment (RigNet), y cuándo están juntos, ProximityGate (RigCore).
//
//   - Multipeer, con su propio servicio (`zero-alta`): no toca el enlace del soporte.
//   - Nearby Interaction (UWB) mide la distancia. Sin UWB en alguno de los dos, el QR.
//
// Todo en el hilo principal.

import MultipeerConnectivity
import NearbyInteraction
import RigCore
import RigNet
import UIKit

final class ProximityPairingController: UIViewController {
    /// 15 caracteres como mucho; va también en NSBonjourServices del Info.plist.
    private static let serviceType = "zero-alta"
    private static let idKey = "id"
    /// Lo que se espera a que el otro acepte la invitación, en s.
    private static let inviteTimeoutS: TimeInterval = 15
    /// Cada cuánto se vuelve a buscar mientras no haya nadie, en s.
    private static let retryS: TimeInterval = 5
    /// Lo que se enseña el «Listo» antes de cerrar, en s.
    private static let doneS: TimeInterval = 1.4
    /// Lo que se espera a que salga el último mensaje antes de desconectar, en s: `disconnect`
    /// tira lo que esté en la cola, y el otro diría «se perdió» en vez de «se canceló».
    private static let flushS: TimeInterval = 0.5
    private static let ringSide: CGFloat = 220
    private static let ringWidth: CGFloat = 10
    /// El teal de Zero, el acento de la app.
    private static let accent = UIColor(red: 0, green: 0xB8 / 255, blue: 0xA9 / 255, alpha: 1)

    static var isSupported: Bool { NISession.deviceCapabilities.supportsPreciseDistanceMeasurement }

    private let onResult: (Result<Bool, ProximityPairingError>) -> Void
    private var finished = false

    private let myId = UUID().uuidString
    private let peerID = MCPeerID(displayName: String(UIDevice.current.name.prefix(20)))
    private lazy var session = MCSession(peer: peerID, securityIdentity: nil, encryptionPreference: .required)
    private var advertiser: MCNearbyServiceAdvertiser?
    private var browser: MCNearbyServiceBrowser?
    private var retry: Timer?
    /// El otro, desde que se le invita o invita. Uno solo: un tercero que busque no entra.
    private var peer: MCPeerID?
    private var enrollment: ProximityEnrollment?
    private var nearby: NISession?
    private var peerToken: NIDiscoveryToken?
    private var gate = ProximityGate()
    /// Ya se enseña el código, lo midiera este o el otro.
    private var isTogether = false

    private let status = UILabel()
    private let detail = UILabel()
    private let codeLabel = UILabel()
    private let ringView = UIView()
    private let track = CAShapeLayer()
    private let ring = CAShapeLayer()
    private let icon = UIImageView()
    private let confirmButton = UIButton(type: .system)
    private let cancelButton = UIButton(type: .system)

    init(onResult: @escaping (Result<Bool, ProximityPairingError>) -> Void) {
        self.onResult = onResult
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("no se usa") }

    // MARK: - Ciclo de vida

    override func viewDidLoad() {
        super.viewDidLoad()
        buildView()
        show("Buscando el otro iPhone", "Ábrelo, entra en Zero y pulsa «Emparejar acercando».")
        session.delegate = self
        search()
        let t = Timer(timeInterval: Self.retryS, repeats: true) { [weak self] _ in
            guard let self, peer == nil, !finished else { return }
            search()
        }
        RunLoop.main.add(t, forMode: .common)
        retry = t
    }

    private func search() {
        // El anuncio sigue vivo solo, y rehacerlo cortaría una invitación que esté llegando.
        if advertiser == nil {
            let a = MCNearbyServiceAdvertiser(peer: peerID, discoveryInfo: [Self.idKey: myId],
                                              serviceType: Self.serviceType)
            a.delegate = self
            a.startAdvertisingPeer()
            advertiser = a
        }
        browser?.delegate = nil
        browser?.stopBrowsingForPeers()
        let b = MCNearbyServiceBrowser(peer: peerID, serviceType: Self.serviceType)
        b.delegate = self
        b.startBrowsingForPeers()
        browser = b
    }

    private func stopSearch() {
        advertiser?.delegate = nil
        advertiser?.stopAdvertisingPeer()
        advertiser = nil
        browser?.delegate = nil
        browser?.stopBrowsingForPeers()
        browser = nil
    }

    private func finish(_ resultado: Result<Bool, ProximityPairingError>) {
        guard !finished else { return }
        finished = true
        retry?.invalidate()
        stopSearch()
        nearby?.delegate = nil
        nearby?.invalidate()
        session.delegate = nil
        let s = session
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.flushS) { s.disconnect() }
        dismiss(animated: true) { self.onResult(resultado) }
    }

    @objc private func cancelTapped() {
        send([ProximityEnrollment.cancelMessage()])
        finish(.success(false))
    }

    @objc private func confirmTapped() {
        guard let enrollment else { return }
        confirmButton.isEnabled = false
        confirmButton.alpha = 0.5
        show("Esperando al otro iPhone", "Toca «Emparejar» también en \(enrollment.peerName).")
        attempt { try enrollment.confirm() }
        checkDone()
    }

    // MARK: - El alta

    private func connected() {
        // El de id menor invita, y por eso empieza.
        guard enrollment == nil, let iniciador = isInitiator else { return }
        let e = ProximityEnrollment(initiator: iniciador, name: peerID.displayName)
        e.save = { try KeychainText.linkSecret.write($0) }
        e.onPeerToken = { [weak self] in self?.range(with: $0) }
        e.onPeerNear = { [weak self] in self?.together() }
        enrollment = e
        attempt { try e.start() }
    }

    private var isInitiator: Bool?

    /// Hace algo del alta y manda lo que salga; si falla, se acabó y se dice por qué.
    private func attempt(_ paso: () throws -> [Data]) {
        do {
            send(try paso())
        } catch let error as ProximityEnrollment.Failure {
            finish(.failure(.init(message: error.description)))
        } catch {
            finish(.failure(.init(message: "No se pudo guardar el alta en este iPhone.")))
        }
    }

    private func send(_ mensajes: [Data]) {
        guard !session.connectedPeers.isEmpty else { return }
        for m in mensajes { try? session.send(m, toPeers: session.connectedPeers, with: .reliable) }
    }

    private func received(_ data: Data) {
        guard let e = enrollment else { return }
        let sinCodigo = e.code == nil
        attempt { try e.receive(data) }
        guard !finished else { return }
        if e.failed {
            // Este no pudo guardar: el otro ya lo sabe.
            finish(.failure(.init(message: "No se pudo guardar el alta en este iPhone.")))
            return
        }
        if sinCodigo, e.code != nil { startRanging() }
        checkDone()
    }

    private func checkDone() {
        guard enrollment?.done == true, !finished else { return }
        icon.image = UIImage(systemName: "checkmark.circle.fill")
        confirmButton.isHidden = true
        cancelButton.isHidden = true
        codeLabel.isHidden = true
        show("Listo", "Los dos iPhone ya son del mismo soporte.")
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        // Se deja un momento: el último mensaje tiene que salir antes de desconectar.
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.doneS) { [weak self] in self?.finish(.success(true)) }
    }

    // MARK: - La distancia

    private func startRanging() {
        show("Acerca los dos iPhone", "A unos 10 cm, sin que se toquen.")
        let n = NISession()
        n.delegate = self
        n.delegateQueue = .main
        nearby = n
        guard let token = n.discoveryToken,
              let datos = try? NSKeyedArchiver.archivedData(withRootObject: token, requiringSecureCoding: true),
              let e = enrollment
        else {
            finish(.failure(.noUwb))
            return
        }
        if let peerToken { n.run(NINearbyPeerConfiguration(peerToken: peerToken)) }
        attempt { try e.send(token: datos) }
    }

    private func range(with datos: Data) {
        guard let token = try? NSKeyedUnarchiver.unarchivedObject(ofClass: NIDiscoveryToken.self, from: datos) else {
            return
        }
        peerToken = token
        nearby?.run(NINearbyPeerConfiguration(peerToken: token))
    }

    private func measured(_ metros: Double?) {
        guard !isTogether else { return }
        gate.add(distanceM: metros)
        ring.strokeEnd = metros.map { ProximityGate.progress(distanceM: $0) } ?? 0
        guard gate.isNear, let e = enrollment else { return }
        together()
        attempt { try e.sendNear() }
    }

    private func together() {
        guard !isTogether, let e = enrollment, let code = e.code else { return }
        isTogether = true
        ring.strokeEnd = 1
        UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
        UIView.animate(withDuration: 0.35, delay: 0, usingSpringWithDamping: 0.5, initialSpringVelocity: 1) {
            self.ringView.transform = CGAffineTransform(scaleX: 1.12, y: 1.12)
        } completion: { _ in
            UIView.animate(withDuration: 0.25) { self.ringView.transform = .identity }
        }
        codeLabel.text = code
        codeLabel.accessibilityLabel = "Código " + code.map(String.init).joined(separator: " ")
        codeLabel.isHidden = false
        confirmButton.isHidden = false
        show(e.peerName, "Comprueba que los dos iPhone enseñan este código.")
    }

    // MARK: - La pantalla

    private func show(_ titulo: String, _ texto: String) {
        status.text = titulo
        detail.text = texto
    }

    private func buildView() {
        view.backgroundColor = .black
        status.font = .systemFont(ofSize: 26, weight: .semibold)
        status.textColor = .white
        detail.font = .systemFont(ofSize: 16)
        detail.textColor = .lightGray
        for l in [status, detail] {
            l.textAlignment = .center
            l.numberOfLines = 0
        }
        codeLabel.font = .monospacedDigitSystemFont(ofSize: 44, weight: .bold)
        codeLabel.textColor = .white
        codeLabel.isHidden = true

        let radio = (Self.ringSide - Self.ringWidth) / 2
        let circulo = UIBezierPath(arcCenter: CGPoint(x: Self.ringSide / 2, y: Self.ringSide / 2), radius: radio,
                                   startAngle: -.pi / 2, endAngle: 1.5 * .pi, clockwise: true).cgPath
        for (capa, color) in [(track, UIColor.darkGray), (ring, Self.accent)] {
            capa.path = circulo
            capa.fillColor = nil
            capa.strokeColor = color.cgColor
            capa.lineWidth = Self.ringWidth
            capa.lineCap = .round
            ringView.layer.addSublayer(capa)
        }
        ring.strokeEnd = 0
        icon.image = UIImage(systemName: "iphone.gen3.radiowaves.left.and.right")
        icon.tintColor = .white
        icon.contentMode = .scaleAspectFit
        icon.translatesAutoresizingMaskIntoConstraints = false
        ringView.addSubview(icon)

        confirmButton.setTitle("Emparejar", for: .normal)
        confirmButton.setTitleColor(.black, for: .normal)
        confirmButton.backgroundColor = Self.accent
        confirmButton.layer.cornerRadius = 26
        confirmButton.titleLabel?.font = .systemFont(ofSize: 18, weight: .semibold)
        confirmButton.addTarget(self, action: #selector(confirmTapped), for: .touchUpInside)
        confirmButton.isHidden = true
        cancelButton.setTitle("Cancelar", for: .normal)
        cancelButton.setTitleColor(.lightGray, for: .normal)
        cancelButton.titleLabel?.font = .systemFont(ofSize: 17)
        cancelButton.addTarget(self, action: #selector(cancelTapped), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [ringView, status, detail, codeLabel, confirmButton, cancelButton])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 18
        stack.setCustomSpacing(36, after: ringView)
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -24),
            stack.centerYAnchor.constraint(equalTo: safe.centerYAnchor),
            ringView.widthAnchor.constraint(equalToConstant: Self.ringSide),
            ringView.heightAnchor.constraint(equalToConstant: Self.ringSide),
            icon.centerXAnchor.constraint(equalTo: ringView.centerXAnchor),
            icon.centerYAnchor.constraint(equalTo: ringView.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 96),
            icon.heightAnchor.constraint(equalToConstant: 96),
            confirmButton.widthAnchor.constraint(equalTo: stack.widthAnchor),
            confirmButton.heightAnchor.constraint(equalToConstant: 52),
            cancelButton.heightAnchor.constraint(equalToConstant: 48),
        ])
    }
}

// MARK: - Multipeer (sus avisos llegan por colas suyas)

extension ProximityPairingController: MCNearbyServiceBrowserDelegate, MCNearbyServiceAdvertiserDelegate {
    nonisolated func browser(_: MCNearbyServiceBrowser, foundPeer otro: MCPeerID, withDiscoveryInfo info: [String: String]?) {
        DispatchQueue.main.async { [self] in
            // Los dos se ven: invita solo el de id menor, o se cruzarían dos invitaciones.
            guard peer == nil, let suId = info?[Self.idKey], myId < suId, let browser else { return }
            peer = otro
            isInitiator = true
            browser.invitePeer(otro, to: session, withContext: nil, timeout: Self.inviteTimeoutS)
        }
    }

    nonisolated func browser(_: MCNearbyServiceBrowser, lostPeer _: MCPeerID) {}

    nonisolated func browser(_: MCNearbyServiceBrowser, didNotStartBrowsingForPeers _: Error) { searchFailed() }
    nonisolated func advertiser(_: MCNearbyServiceAdvertiser, didNotStartAdvertisingPeer _: Error) { searchFailed() }

    /// Casi siempre es el permiso de red local: sin decirlo, buscaría para siempre.
    private nonisolated func searchFailed() {
        DispatchQueue.main.async { [self] in
            guard enrollment == nil else { return }
            finish(.failure(.init(message: "No se pudo buscar el otro iPhone: activa «Red local» para Zero en Ajustes.")))
        }
    }

    nonisolated func advertiser(_: MCNearbyServiceAdvertiser, didReceiveInvitationFromPeer otro: MCPeerID,
                    withContext _: Data?, invitationHandler: @escaping (Bool, MCSession?) -> Void) {
        DispatchQueue.main.async { [self] in
            // Aceptar aquí no da nada: el alta pide estar juntos, el código y un toque.
            guard peer == nil else { return invitationHandler(false, nil) }
            peer = otro
            isInitiator = false
            invitationHandler(true, session)
        }
    }
}

extension ProximityPairingController: MCSessionDelegate {
    nonisolated func session(_: MCSession, peer otro: MCPeerID, didChange state: MCSessionState) {
        DispatchQueue.main.async { [self] in
            guard otro == peer, !finished, enrollment?.done != true else { return }
            switch state {
            case .connected:
                stopSearch()
                connected()
            case .notConnected:
                if enrollment != nil {
                    finish(.failure(.init(message: "Se perdió el otro iPhone: prueba otra vez.")))
                } else {
                    // La invitación no llegó a nada: el temporizador vuelve a buscar.
                    peer = nil
                    isInitiator = nil
                }
            default:
                break
            }
        }
    }

    nonisolated func session(_: MCSession, didReceive data: Data, fromPeer otro: MCPeerID) {
        DispatchQueue.main.async { [self] in
            guard otro == peer, !finished else { return }
            // El primer mensaje puede adelantarse al aviso de «conectado».
            connected()
            received(data)
        }
    }

    nonisolated func session(_: MCSession, didReceive _: InputStream, withName _: String, fromPeer _: MCPeerID) {}
    nonisolated func session(_: MCSession, didStartReceivingResourceWithName _: String, fromPeer _: MCPeerID, with _: Progress) {}
    nonisolated func session(_: MCSession, didFinishReceivingResourceWithName _: String, fromPeer _: MCPeerID, at _: URL?,
                 withError _: Error?) {}
}

// MARK: - Nearby Interaction (por la cola principal)

extension ProximityPairingController: NISessionDelegate {
    func session(_: NISession, didUpdate objetos: [NINearbyObject]) {
        guard let o = objetos.first(where: { $0.discoveryToken == peerToken }) else { return }
        measured(o.distance.map(Double.init))
    }

    func session(_: NISession, didRemove _: [NINearbyObject], reason _: NINearbyObject.RemovalReason) {
        measured(nil)
        // Tras perderlo hay que volver a pedirlo con la misma configuración.
        if let peerToken { nearby?.run(NINearbyPeerConfiguration(peerToken: peerToken)) }
    }

    func sessionSuspensionEnded(_: NISession) {
        if let peerToken { nearby?.run(NINearbyPeerConfiguration(peerToken: peerToken)) }
    }

    func session(_: NISession, didInvalidateWith error: Error) {
        guard !isTogether else { return }
        if (error as? NIError)?.code == .userDidNotAllow {
            finish(.failure(.init(message: "Sin permiso de «Interacciones cercanas»: actívalo en Ajustes, o usa el QR.")))
        } else {
            finish(.failure(.init(message: "No se pudo medir la distancia: prueba otra vez o usa el QR.")))
        }
    }
}

struct ProximityPairingError: Error {
    let message: String

    static let noUwb = ProximityPairingError(message: "Este iPhone no mide distancias (sin UWB): usa el QR de alta.")
}

enum ProximityPairing {
    /// Enseña la hoja y espera: `true`, dados de alta; `false`, cancelado.
    @MainActor
    static func present() async throws -> Bool {
        guard ProximityPairingController.isSupported else { throw ProximityPairingError.noUwb }
        guard let top = QrScanner.topViewController() else { return false }
        return try await withCheckedThrowingContinuation { c in
            top.present(ProximityPairingController { c.resume(with: $0.mapError { $0 as Error }) }, animated: true)
        }
    }
}
