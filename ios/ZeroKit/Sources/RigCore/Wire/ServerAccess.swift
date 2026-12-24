// El acceso al servidor guardado en este iPhone: el suyo, y el que le presta el principal (A-03).
//
// El segundo iPhone lo recibe al enlazar, para poder tomar el relevo. Con un servidor por partido
// (ADR 0038) el suyo puede ser de otra organización: por eso manda siempre el prestado, va aparte y
// se devuelve al cerrar la cámara. Así nadie acaba publicando en el servidor de otro.

import Foundation

/// Donde se guarda un texto: el Keychain en la app, la memoria en las pruebas.
public protocol TextStore: Sendable {
    func read() throws -> String?
    func write(_ text: String) throws
    func delete() throws
}

public struct ServerAccess: Sendable {
    private let own: any TextStore
    private let borrowed: any TextStore

    public init(own: any TextStore, borrowed: any TextStore) {
        self.own = own
        self.borrowed = borrowed
    }

    /// El QR Soporte que vale ahora mismo.
    public func current() throws -> String? {
        try borrowed.read() ?? own.read()
    }

    /// El de este iPhone: lo leyó de un QR o se lo dio la nube. Solo entra uno que se lee.
    public func save(_ text: String) throws {
        _ = try VpsPairing.parse(text)
        try own.write(text.trimmingCharacters(in: .whitespacesAndNewlines))
        try borrowed.delete()
    }

    /// El del principal, al enlazar.
    public func borrow(_ text: String, nowS: Int64) throws {
        _ = try VpsPairing.parse(text, nowS: nowS)
        try borrowed.write(text)
    }

    /// Al cerrar la cámara. El de este iPhone se queda.
    public func giveBack() throws {
        try borrowed.delete()
    }

    public func clear() throws {
        try borrowed.delete()
        try own.delete()
    }
}
