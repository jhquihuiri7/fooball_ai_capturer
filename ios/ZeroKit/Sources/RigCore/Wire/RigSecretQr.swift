// El QR de alta del soporte (IOS-97, ADR 0023 §3): lleva el secreto S de un móvil al otro.
//
//     {"zero_rig":1, "s":"<S en base64>", "exp":<segundos de hora de pared>}
//
// Es un JSON a propósito: el lector de «Servidor» nunca pone un JSON en su campo, que se ve
// en pantalla. Y sin la clave `v`, para que no pase por un QR Soporte del VPS.
//
// **De un solo uso**: cada vez que se enseña lleva un secreto nuevo, que solo se adopta al
// confirmar que el otro lo leyó, y caduca a los `ttlS`. Dar de alta otra vez deja sin valor
// cualquier QR anterior. Lo que no evita: quien fotografíe el QR mientras se adopta tiene S;
// por eso se hace con los dos móviles en la mano, y repetir el alta lo revoca.
//
// Todo pasa en nativo: S no llega a Dart, ni a un log, ni a un error.

import Foundation

public enum RigSecretQrError: Error, Equatable, CustomStringConvertible {
    case notRigQr
    case version
    case malformed
    case expired

    /// Para la pantalla. Nunca lleva el contenido del QR.
    public var description: String {
        switch self {
        case .notRigQr: "Ese QR no es el de alta: en el otro iPhone, «Mostrar QR de alta»."
        case .version: "Ese QR de alta es de otra versión: actualiza Zero en los dos iPhone."
        case .malformed: "El QR de alta no se lee bien: genera otro."
        case .expired: "Ese QR de alta caducó: genera otro en el otro iPhone."
        }
    }
}

public struct RigSecretQr: Equatable, Sendable, CustomStringConvertible {
    /// La versión del formato.
    public static let version = 1
    /// Lo que mide S, en bytes (ADR 0023 §3).
    public static let secretBytes = 32
    /// Lo que vale un QR en pantalla, en s: de sobra para apuntar con el otro móvil.
    public static let ttlS: Int64 = 120

    static let versionKey = "zero_rig"
    static let secretKey = "s"
    static let expiryKey = "exp"

    public let secret: Data
    /// Cuándo caduca, en segundos de hora de pared.
    public let expiresS: Int64

    /// Para los logs: sin el secreto.
    public var description: String { "RigSecretQr(caduca \(expiresS))" }

    init(secret: Data, expiresS: Int64) {
        self.secret = secret
        self.expiresS = expiresS
    }

    /// Un alta nueva: 32 B del generador del sistema, que en las plataformas de Apple es
    /// criptográficamente seguro.
    public static func fresh(
        nowS: Int64, generate: () -> Data = ControlKeySource.randomDeviceSecret
    ) -> RigSecretQr {
        RigSecretQr(secret: generate(), expiresS: nowS + ttlS)
    }

    /// El secreto como se guarda en el Keychain (el formato de `RigSecretSource`).
    public var keychainText: String { secret.base64EncodedString() }

    /// Lo que va en el QR.
    public var text: String {
        #"{"\#(Self.versionKey)":\#(Self.version),"\#(Self.secretKey)":"\#(keychainText)","\#(Self.expiryKey)":\#(expiresS)}"#
    }

    /// Lee lo escaneado. Rechaza lo que no sea un QR de alta vigente.
    public static func parse(_ text: String, nowS: Int64) throws -> RigSecretQr {
        guard let raiz = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any],
              let v = raiz[versionKey]
        else { throw RigSecretQrError.notRigQr }
        guard v as? Int == version else { throw RigSecretQrError.version }
        guard let s = (raiz[secretKey] as? String).flatMap({ Data(base64Encoded: $0) }),
              s.count == secretBytes,
              let exp = (raiz[expiryKey] as? NSNumber)?.int64Value
        else { throw RigSecretQrError.malformed }
        guard nowS < exp else { throw RigSecretQrError.expired }
        return RigSecretQr(secret: s, expiresS: exp)
    }
}
