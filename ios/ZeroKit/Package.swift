// swift-tools-version: 6.0
// ZeroKit: las tres capas nativas de la app (IOS-02, plan de dos móviles).
//
//   RigCore  — Swift puro, solo Foundation. Swift 6 estricto desde el principio
//              (decisión 17 del plan): es lo que se replica contra los dorados del
//              servidor y lo que algún día correrá en Windows con el toolchain de Swift.
//   RigMedia — lo que toca AVFoundation, Metal, Core ML y VideoToolbox.
//   RigNet   — Network y libsrt (CSrt, IOS-55).
//
// Capas: RigCore no importa a nadie; RigMedia y RigNet solo a RigCore. Lo vigila
// tools/check_layers.sh, la réplica del .importlinter del servidor.

import PackageDescription

let package = Package(
    name: "ZeroKit",
    platforms: [
        // macOS también: RigCoreTests y RigMediaTests corren en el Mac con
        // `swift test`, sin simulador. CoreVideo existe en las dos plataformas.
        .iOS("26.0"),
        .macOS("26.0"),
    ],
    products: [
        .library(name: "RigCore", targets: ["RigCore"]),
        .library(name: "RigMedia", targets: ["RigMedia"]),
        .library(name: "RigNet", targets: ["RigNet"]),
    ],
    targets: [
        .target(
            name: "RigCore",
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .target(
            name: "RigMedia",
            dependencies: ["RigCore"],
            // Los .metal compilan a default.metallib dentro de Bundle.module.
            resources: [
                .process("Metal/Shaders.metal"),
                .process("Metal/Kernels/Reproject.metal"),
                .process("Metal/Kernels/ComposeProgram.metal"),
                .process("Metal/Kernels/Preprocess.metal"),
            ],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        // libsrt 1.5 con mbedTLS, estático, en un xcframework propio (IOS-55): lo deja
        // tools/build_libsrt.sh. Módulo CSrt y librería libcsrt.a, para no chocar con el
        // libsrt de SRTHaishinKit en el Runner hasta que se retire (IOS-91).
        .binaryTarget(name: "CSrt", path: "Frameworks/CSrt.xcframework"),
        .target(
            name: "RigNet",
            dependencies: ["RigCore", "CSrt"],
            swiftSettings: [.swiftLanguageMode(.v5)],
            linkerSettings: [.linkedLibrary("c++")]
        ),
        .testTarget(
            name: "RigCoreTests",
            dependencies: ["RigCore"],
            // Golden/ lo deja `export_golden.py --sync` del servidor (REF-10) y lo
            // verifica el arnés de IOS-03 contra golden-manifest.json. Fixtures/ son
            // los casos compartidos Dart/Swift (IOS-13), fuera del manifiesto adrede.
            resources: [.copy("Golden"), .copy("Fixtures")],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "RigMediaTests",
            dependencies: ["RigMedia", "RigCore"],
            // BenchResources/ lo rellena quien lanza el banco de modelos (SPK-50):
            // bench.json, los .mlpackage y los bundles dorados de ML-12. En git solo
            // vive su README; sin bench.json el banco se salta solo.
            resources: [.copy("BenchResources"), .copy("Fixtures")],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "RigNetTests",
            // RigMedia solo en las pruebas: el programa sintético de IOS-56 sale del
            // VideoEncoder y el AacEncoder de verdad. RigNet sigue sin importarlo.
            // CSrt, para poner un servidor SRT dentro de la prueba (A-04).
            dependencies: ["RigNet", "RigMedia", "CSrt"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
