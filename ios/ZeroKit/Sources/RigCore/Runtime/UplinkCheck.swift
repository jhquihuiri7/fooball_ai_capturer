// Cuánto sube este iPhone al servidor, probado antes de emitir (A-04): la cuenta, sin red.
//
// Tres tramos, de un tercio de lo que pide el programa hasta todo, y se para en el primero que el
// servidor no confirma. De menos a más porque mandar de golpe más de lo que cabe atasca la red, y
// entonces solo confirma la mitad de lo que da.
//
// Medido en Linux con libsrt y MediaMTX 1.21.1, con una red de mentira en medio (2026-12-24). Con
// topes de 6, 3,5 y 1 Mbit/s dijo 5,9, 3,5 y 1,2. Con un 15 % de pérdida, la de Starlink del 25 de
// octubre, 14,8 % reenviado. Con 600 ms de ida y vuelta y un tope de 5 Mbit/s, 4,9.

import Foundation

/// Cómo va lo que se ha mandado por la conexión de la prueba.
public struct UplinkLinkState: Equatable, Sendable {
    /// Bytes mandados que el servidor aún no ha confirmado.
    public var unconfirmedBytes: Int
    /// La parte de los paquetes que eran repetidos, de 0 a 1.
    public var resent: Double
    public var rttMs: Double

    public init(unconfirmedBytes: Int, resent: Double, rttMs: Double) {
        self.unconfirmedBytes = unconfirmedBytes
        self.resent = resent
        self.rttMs = rttMs
    }
}

/// La conexión de la prueba. En la app, un `SrtSocket`.
public protocol UplinkLink {
    /// Manda sin esperar y devuelve los bytes que entraron.
    func send(_ data: Data) throws -> Int
    func uplinkState() throws -> UplinkLinkState
}

public struct UplinkCheck: Equatable, Sendable {
    /// Lo más que confirmó el servidor, en bits por segundo.
    public let confirmedBps: Int
    /// Los tramos que llegaron enteros, de `steps`. Con todos, el programa cabe.
    public let stepsPassed: Int
    public let resent: Double
    public let rttMs: Double

    public static let steps = 3
    /// Lo que añaden el audio, TS y SRT al video del programa.
    static let overhead = 1.15
    /// Segundos que se miden en cada tramo.
    static let measureS = 1.3
    /// Segundos sin medir al empezar un tramo, mientras las confirmaciones cogen el ritmo: vez y
    /// media lo que tardó en conectar, que son dos idas y vueltas.
    static let settlePerConnect = 1.5
    static let settleS = 1.2...2.0
    /// La parte que se tiene que confirmar para dar por bueno un tramo: siempre hay algo en camino.
    static let enough = 0.9
    /// Segundos entre dos envíos.
    static let tickS = 0.01
    /// Paquetes TS de relleno: lo más que se manda de una vez, unos 75 ms al ritmo mayor.
    static let filler = Data([[0x47, 0x1F, 0xFF, 0x10], [UInt8](repeating: 0xFF, count: 184)].joined())
        .repeated(50 * ProgramSrt.payloadBytes / 188)

    /// Bloquea mientras prueba, hasta unos diez segundos. nil si `isCancelled` la cortó.
    public static func run(
        over link: some UplinkLink, videoBps: Int, connectS: Double,
        now: () -> Double, wait: (Double) -> Void, isCancelled: () -> Bool = { false }
    ) throws -> UplinkCheck? {
        let settle = min(max(connectS * settlePerConnect, settleS.lowerBound), settleS.upperBound)
        var sent = 0, best = 0.0, passed = 0
        for step in 1...steps {
            let bps = Double(videoBps) * overhead * Double(step) / Double(steps)
            let start = now(), before = sent
            var from: (at: Double, confirmed: Int)?
            while now() - start < settle + measureS {
                if isCancelled() { return nil }
                let due = Int((now() - start) * bps / 8) - (sent - before)
                let whole = min(due / ProgramSrt.payloadBytes * ProgramSrt.payloadBytes, filler.count)
                if whole > 0 { sent += try link.send(filler.prefix(whole)) }
                if from == nil, now() - start >= settle {
                    from = (now(), sent - (try link.uplinkState()).unconfirmedBytes)
                }
                wait(tickS)
            }
            let confirmed = sent - (try link.uplinkState()).unconfirmedBytes
            guard let from, now() > from.at else { break }
            let got = Double(confirmed - from.confirmed) * 8 / (now() - from.at)
            best = max(best, got)
            guard got >= bps * enough else { break }
            passed = step
        }
        let last = try link.uplinkState()
        return UplinkCheck(confirmedBps: Int(best), stepsPassed: passed, resent: last.resent, rttMs: last.rttMs)
    }
}

private extension Data {
    func repeated(_ times: Int) -> Data {
        var out = Data(capacity: count * times)
        for _ in 0..<times { out.append(self) }
        return out
    }
}
