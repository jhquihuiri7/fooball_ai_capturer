// Los modelos que van dentro de la app (IOS-134): la carpeta Models/ del bundle, con su manifiesto.
//
// Antes el detector se copiaba por cable a cada iPhone, y en uno nuevo la cámara no seguía el juego.
// El manifiesto lo genera football-ai desde models/registry.yaml (REF-19, REF-34), y el .mlpackage es
// el que entregó el repo de entrenamiento (ML-35). Va sin compilar: el iPhone lo compila al montar, en
// décimas, y la app no queda atada a una versión de Xcode.

import Foundation

public struct BundledModels: Sendable {
    /// La carpeta dentro de la app, y el nombre del detector de jugadores en el registro (REF-34).
    public static let folderName = "Models"
    public static let playersName = "players-centernet-mnv4"

    public let folder: URL
    public let manifest: ModelManifest

    /// Falla, con un motivo legible, si falta el manifiesto o no vale.
    public init(folder: URL) throws {
        self.folder = folder
        manifest = try ModelManifest.load(from: folder.appendingPathComponent("manifest.json"))
    }

    /// El detector de jugadores: su paquete y su ficha. nil si esta versión no lo lleva.
    public var players: (url: URL, entry: ModelManifest.Entry)? {
        guard let ficha = manifest.models[Self.playersName] else { return nil }
        let paquete = folder.appendingPathComponent(ficha.file, isDirectory: true)
        guard FileManager.default.fileExists(atPath: paquete.path) else { return nil }
        return (paquete, ficha)
    }
}
