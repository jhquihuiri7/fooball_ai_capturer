// La prueba de subida por el mismo SRT del programa (A-04): mismo servidor, mismo puerto y misma
// clave. Así dice también si la red no deja pasar el UDP, que es lo que falla en muchos Wi-Fi aunque
// lo demás tenga internet.
//
// No estorba a quien esté emitiendo. La latencia que pide es más larga que toda la prueba, y hasta
// que pasa SRT no entrega nada: cuando se cierra, MediaMTX no ha leído ni un paquete, así que no
// publica en `programa`. Comprobado con MediaMTX 1.21.1 y un programa en marcha. Con la latencia de
// siempre sí lee, y corta al pasar de 1 MiB sin encontrar video.

import Foundation
import RigCore

extension SrtSocket: UplinkLink {
    public func uplinkState() throws -> UplinkLinkState {
        let s = try stats()
        return UplinkLinkState(
            unconfirmedBytes: Int(s.sendBufferPackets) * ProgramSrt.payloadBytes,
            resent: s.packetsSent > 0 ? Double(s.packetsRetransmitted) / Double(s.packetsSent) : 0,
            rttMs: s.rttMs
        )
    }
}

/// Una prueba. Se usa una vez: cancelada, lo queda.
public final class UplinkProbe: @unchecked Sendable {
    /// Milisegundos: el doble de lo que puede durar la prueba.
    static let latencyMs: Int32 = 20_000
    /// Con mucha pérdida, el saludo de SRT a veces no llega a la primera.
    static let connectAttempts = 3

    private let connectTimeoutMs: Int32
    private let lock = NSLock()
    private var cancelled = false

    public init(connectTimeoutMs: Int32 = ProgramSrt.connectTimeoutMs) {
        self.connectTimeoutMs = connectTimeoutMs
    }

    /// La corta en marcha: EMITIR no espera a nadie ni comparte la subida.
    public func cancel() {
        lock.lock(); defer { lock.unlock() }
        cancelled = true
    }

    private var isCancelled: Bool {
        lock.lock(); defer { lock.unlock() }
        return cancelled
    }

    /// Bloquea hasta que acaba. nil si se canceló.
    public func run(to target: ProgramSrtTarget, videoBps: Int) throws -> UplinkCheck? {
        let socket = SrtSocket()
        defer { socket.close() }
        for attempt in 1...Self.connectAttempts {
            if isCancelled { return nil }
            let start = Self.nowS()
            do {
                try socket.connect(to: target, latencyMs: Self.latencyMs, timeoutMs: connectTimeoutMs)
            } catch SrtError.timeout where attempt < Self.connectAttempts {
                continue
            }
            return try UplinkCheck.run(
                over: socket, videoBps: videoBps, connectS: Self.nowS() - start, now: Self.nowS,
                wait: { Thread.sleep(forTimeInterval: $0) }, isCancelled: { self.isCancelled }
            )
        }
        return nil
    }

    private static func nowS() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e9 }
}
