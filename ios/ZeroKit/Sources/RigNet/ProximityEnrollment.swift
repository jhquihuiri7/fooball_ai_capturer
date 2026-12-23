// El alta acercando los dos iPhone (2026-12-21): cómo se pasa el secreto del soporte S sin QR.
//
// Multipeer cifra, pero no dice con quién habla. Por eso el secreto va además con una clave
// propia, y los dos enseñan el mismo código:
//
//   A → B  commit   SHA256(pkA ‖ nA)
//   B → A  key      pkB, nB
//   A → B  open     pkA, nA           (B comprueba el commit)
//   ambos  K = HKDF(X25519, salt = SHA256(pkA ‖ nA ‖ pkB ‖ nB)); código = 6 cifras del mismo
//   ambos  token    el de Nearby Interaction, sellado con K: la distancia es la del par de K
//   ambos  near     sellado, el primero que los mide juntos: así enseñan el código a la vez
//   ambos  ok       sellado, cuando su operador toca «Emparejar»
//   A → B  secret   S nuevo, sellado, solo con los dos ok
//   B → A  saved    B ya lo guardó; entonces lo guarda A
//
// El commit impide que alguien en medio pruebe claves hasta dar con el mismo código: tiene un
// intento entre un millón. Que los códigos coincidan lo mira el operador.
//
// Sin red, reloj ni pantalla: entran y salen bytes, y así se prueba. Una instancia, un alta.

import CryptoKit
import Foundation
import RigCore

public final class ProximityEnrollment {
    public enum Failure: Error, Equatable, CustomStringConvertible {
        case protocolError
        case commitment
        case cancelledByPeer
        case peerCouldNotSave

        public var description: String {
            switch self {
            case .protocolError: "Los dos iPhone no se entendieron: actualiza Zero en los dos y prueba otra vez."
            case .commitment: "El otro iPhone no pasó la comprobación de seguridad: prueba otra vez."
            case .cancelledByPeer: "Se canceló en el otro iPhone."
            case .peerCouldNotSave: "El otro iPhone no pudo guardar el alta: prueba otra vez."
            }
        }
    }

    static let version = 1
    static let nonceBytes = 16
    /// Las cifras del código. Con el commit, quien se ponga en medio tiene un solo intento.
    static let codeModulus: UInt32 = 1_000_000
    static let keyInfo = Data("zero-alta-v1 clave".utf8)
    static let codeInfo = Data("zero-alta-v1 código".utf8)

    struct Message: Codable {
        var v = ProximityEnrollment.version
        var t: String
        var name: String?
        var a: Data?
        var b: Data?
    }

    /// El código que tienen que enseñar los dos («123 456»), en cuanto hay clave.
    public private(set) var code: String?
    public private(set) var peerName = ""
    /// El token de Nearby Interaction del otro, recién llegado.
    public var onPeerToken: ((Data) -> Void)?
    /// El otro ya nos mide juntos.
    public var onPeerNear: (() -> Void)?
    /// Guarda S en base64. Si lanza, el alta falla en los dos.
    public var save: ((String) throws -> Void)?
    public private(set) var done = false
    public private(set) var failed = false

    private let initiator: Bool
    private let name: String
    private let key: Curve25519.KeyAgreement.PrivateKey
    private let nonce: Data
    private let makeSecret: () -> Data
    private var commitment: Data?
    private var sharedKey: SymmetricKey?
    private var sentCount: UInt64 = 0
    private var receivedCount: UInt64 = 0
    private var iConfirmed = false
    private var peerConfirmed = false
    private var secret: Data?

    /// `initiator`: el que invita. Lo decide quien los conecta, uno y solo uno.
    public init(initiator: Bool, name: String, makeSecret: @escaping () -> Data = ControlKeySource.randomDeviceSecret) {
        self.initiator = initiator
        self.name = name
        self.makeSecret = makeSecret
        key = .init()
        nonce = SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
    }

    private var publicKey: Data { key.publicKey.rawRepresentation }

    /// Lo primero que hay que mandar al conectar.
    public func start() throws -> [Data] {
        guard initiator else { return [] }
        return [try encode(.init(t: "commit", name: name, a: Self.commit(publicKey, nonce)))]
    }

    /// El token propio, cuando ya hay clave.
    public func send(token: Data) throws -> [Data] { [try sealed("token", token)] }

    /// Este iPhone mide que están juntos. Solo adelanta la pantalla del otro: lo que da
    /// confianza es que el operador compare los códigos.
    public func sendNear() throws -> [Data] { [try sealed("near")] }

    /// El operador tocó «Emparejar». Repetirlo no hace nada.
    public func confirm() throws -> [Data] {
        guard sharedKey != nil, !iConfirmed, !failed else { return [] }
        iConfirmed = true
        return [try sealed("ok")] + (try secretIfReady())
    }

    /// Un mensaje del otro. Devuelve lo que hay que contestar. Tras un error, el alta se acabó.
    public func receive(_ data: Data) throws -> [Data] {
        guard !failed, !done else { return [] }
        do {
            return try handle(data)
        } catch {
            failed = true
            throw error
        }
    }

    private func handle(_ data: Data) throws -> [Data] {
        guard let m = try? JSONDecoder().decode(Message.self, from: data), m.v == Self.version else {
            throw Failure.protocolError
        }
        switch m.t {
        case "cancel":
            throw Failure.cancelledByPeer
        case "commit":
            guard !initiator, commitment == nil, let c = m.a else { throw Failure.protocolError }
            commitment = c
            peerName = m.name ?? ""
            return [try encode(.init(t: "key", name: name, a: publicKey, b: nonce))]
        case "key":
            guard initiator, sharedKey == nil, let pk = m.a, let n = m.b else { throw Failure.protocolError }
            peerName = m.name ?? ""
            try derive(pkA: publicKey, nA: nonce, pkB: pk, nB: n, theirs: pk)
            return [try encode(.init(t: "open", a: publicKey, b: nonce))]
        case "open":
            guard !initiator, sharedKey == nil, let c = commitment, let pk = m.a, let n = m.b else {
                throw Failure.protocolError
            }
            guard LinkAuth.constantTimeEquals(c, Self.commit(pk, n)) else { throw Failure.commitment }
            try derive(pkA: pk, nA: n, pkB: publicKey, nB: nonce, theirs: pk)
            return []
        case "token":
            onPeerToken?(try open(m))
            return []
        case "near":
            _ = try open(m)
            onPeerNear?()
            return []
        case "ok":
            _ = try open(m)
            peerConfirmed = true
            return try secretIfReady()
        case "secret":
            let s = try open(m)
            // Sin el sí de este operador no se guarda nada, diga lo que diga el otro.
            guard !initiator, iConfirmed, s.count == RigSecretQr.secretBytes else { throw Failure.protocolError }
            do {
                try save?(s.base64EncodedString())
            } catch {
                failed = true
                return [try sealed("unsaved")]
            }
            done = true
            return [try sealed("saved")]
        case "saved":
            _ = try open(m)
            guard initiator, let secret else { throw Failure.protocolError }
            try save?(secret.base64EncodedString())
            done = true
            return []
        case "unsaved":
            _ = try open(m)
            throw Failure.peerCouldNotSave
        default:
            throw Failure.protocolError
        }
    }

    /// Lo que se manda al cancelar, para que el otro no se quede esperando.
    public static func cancelMessage() -> Data { (try? JSONEncoder().encode(Message(t: "cancel"))) ?? Data() }

    private func secretIfReady() throws -> [Data] {
        guard initiator, iConfirmed, peerConfirmed, secret == nil else { return [] }
        let nuevo = makeSecret()
        secret = nuevo
        return [try sealed("secret", nuevo)]
    }

    private static func commit(_ pk: Data, _ n: Data) -> Data { Data(SHA256.hash(data: pk + n)) }

    private func derive(pkA: Data, nA: Data, pkB: Data, nB: Data, theirs: Data) throws {
        guard nA.count == Self.nonceBytes, nB.count == Self.nonceBytes,
              let suya = try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: theirs),
              let comun = try? key.sharedSecretFromKeyAgreement(with: suya)
        else { throw Failure.protocolError }
        let salt = Data(SHA256.hash(data: pkA + nA + pkB + nB))
        sharedKey = comun.hkdfDerivedSymmetricKey(using: SHA256.self, salt: salt, sharedInfo: Self.keyInfo,
                                                  outputByteCount: 32)
        let mac = HMAC<SHA256>.authenticationCode(for: Self.codeInfo, using: SymmetricKey(data: salt))
        let n = Data(mac).prefix(4).reduce(UInt32(0)) { ($0 << 8) | UInt32($1) } % Self.codeModulus
        let cifras = String(format: "%06u", n)
        code = "\(cifras.prefix(3)) \(cifras.suffix(3))"
    }

    private func encode(_ m: Message) throws -> Data { try JSONEncoder().encode(m) }

    /// Lo autenticado de cada mensaje: quién lo manda, qué es y su número de orden, para que
    /// no se pueda repetir, devolver ni cambiar de tipo.
    private func aad(_ type: String, fromInitiator: Bool, _ count: UInt64) -> Data {
        Data("\(fromInitiator ? "A" : "B") \(type) \(count)".utf8)
    }

    private func sealed(_ type: String, _ claro: Data = Data()) throws -> Data {
        guard let sharedKey else { throw Failure.protocolError }
        let caja = try AES.GCM.seal(claro, using: sharedKey,
                                    authenticating: aad(type, fromInitiator: initiator, sentCount))
        sentCount += 1
        return try encode(.init(t: type, a: caja.combined))
    }

    private func open(_ m: Message) throws -> Data {
        guard let sharedKey, let a = m.a, let caja = try? AES.GCM.SealedBox(combined: a),
              let claro = try? AES.GCM.open(caja, using: sharedKey,
                                            authenticating: aad(m.t, fromInitiator: !initiator, receivedCount))
        else { throw Failure.protocolError }
        receivedCount += 1
        return claro
    }
}
