import XCTest

@testable import RigCore

final class ProximityGateTests: XCTestCase {
    func testHacenFaltaVariasMedidasSeguidas() {
        var g = ProximityGate()
        for _ in 1 ..< ProximityGate.neededSamples { g.add(distanceM: 0.1) }
        XCTAssertFalse(g.isNear)
        g.add(distanceM: 0.1)
        XCTAssertTrue(g.isNear)
        // Separarlos para tocar la pantalla no lo deshace.
        g.add(distanceM: 0.8)
        g.add(distanceM: nil)
        XCTAssertTrue(g.isNear)
    }

    func testUnaLejanaOUnHuecoEmpiezanDeNuevo() {
        for corte in [0.5, nil, Double.nan, -1] as [Double?] {
            var g = ProximityGate()
            for _ in 1 ..< ProximityGate.neededSamples { g.add(distanceM: 0.1) }
            g.add(distanceM: corte)
            g.add(distanceM: 0.1)
            XCTAssertFalse(g.isNear)
        }
    }

    func testElCirculoVaDeCeroAUno() {
        XCTAssertEqual(ProximityGate.progress(distanceM: 5), 0)
        XCTAssertEqual(ProximityGate.progress(distanceM: ProximityGate.nearM), 1)
        XCTAssertEqual(ProximityGate.progress(distanceM: 0), 1)
        XCTAssertEqual(ProximityGate.progress(distanceM: .nan), 0)
        XCTAssertGreaterThan(ProximityGate.progress(distanceM: 0.3), ProximityGate.progress(distanceM: 0.6))
    }
}
