// Cuándo dos iPhone están «juntos» para darse de alta acercándolos (2026-12-21).
//
// UWB da la distancia varias veces por segundo, con ruido y con huecos. No basta una medida
// buena: hacen falta varias seguidas, y una lejana o un hueco empiezan de nuevo.

import Foundation

public struct ProximityGate: Sendable {
    /// Metros a los que se dan por juntos. Unos centímetros más que los 10 que se piden en
    /// pantalla: sin tocarse, para no despertar NameDrop. Por afinar con los dos iPhone.
    public static let nearM = 0.15
    /// Metros a los que el círculo empieza a cerrarse.
    public static let farM = 1.0
    /// Medidas seguidas dentro de `nearM`.
    public static let neededSamples = 4

    private var streak = 0
    public private(set) var isNear = false

    public init() {}

    /// Lo cerrado que va el círculo, de 0 (lejos) a 1 (juntos).
    public static func progress(distanceM: Double) -> Double {
        guard distanceM.isFinite else { return 0 }
        return min(1, max(0, (farM - distanceM) / (farM - nearM)))
    }

    /// Una medida; nil si se perdió al otro. Una vez juntos, se queda: el operador necesita
    /// separar los móviles para leer el código y tocar.
    public mutating func add(distanceM: Double?) {
        guard !isNear else { return }
        guard let d = distanceM, d.isFinite, d >= 0, d <= Self.nearM else {
            streak = 0
            return
        }
        streak += 1
        isNear = streak >= Self.neededSamples
    }
}
