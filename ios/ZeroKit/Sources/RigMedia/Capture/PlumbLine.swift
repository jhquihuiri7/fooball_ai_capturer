// La vertical que mide el móvil (IOS-131): cuánto está inclinado, sin calibrar nada.
//
// La necesita la franja del detector: a 1× la cancha casi llena el alto de la imagen y hay que saber en
// qué fila está el horizonte. No pide permiso al usuario: la actitud del móvil es libre en iOS.

import Foundation
import RigCore
#if os(iOS)
import CoreMotion
#endif

public enum PlumbLine {
    /// Hz a los que se piden las muestras.
    private static let rateHz = 50.0
    /// Muestras que se descartan: la fusión del acelerómetro y el giróscopo tarda en asentarse.
    private static let warmUpSamples = 10
    /// Muestras que se promedian: medio segundo, para que no cuente un golpe al trípode.
    private static let samples = 25
    /// Segundos que se espera como mucho.
    private static let timeoutS = 2.0

    /// La gravedad en los ejes del móvil, unitaria; `nil` sin sensor o si no contesta a tiempo.
    public static func measure() async -> Vec3? {
        #if os(iOS)
        let motor = CMMotionManager()
        guard motor.isDeviceMotionAvailable else { return nil }
        motor.deviceMotionUpdateInterval = 1 / rateHz
        motor.startDeviceMotionUpdates()
        defer { motor.stopDeviceMotionUpdates() }
        var suma = Vec3(0, 0, 0), vistas = 0, ultima = 0.0
        let fin = ContinuousClock.now + .seconds(timeoutS)
        while vistas < warmUpSamples + samples, ContinuousClock.now < fin {
            try? await Task.sleep(for: .seconds(1 / rateHz))
            guard let m = motor.deviceMotion, m.timestamp > ultima else { continue }
            ultima = m.timestamp
            vistas += 1
            if vistas > warmUpSamples { suma = suma + Vec3(m.gravity.x, m.gravity.y, m.gravity.z) }
        }
        return suma.norm > 0 ? suma.scaled(by: 1 / suma.norm) : nil
        #else
        return nil
        #endif
    }
}
