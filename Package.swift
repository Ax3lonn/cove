// swift-tools-version:5.10
import PackageDescription

// Cove: notch + sistem izleme + temizlik.
// Her modül ayrı bir kütüphane hedefi; alt ajanlar yalnız kendi hedefini derler:
//   swift build --target CoveCleaner --scratch-path /tmp/cove-<isim>
let package = Package(
    name: "Cove",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "CoveSystem"),
        .target(name: "CoveCleaner"),
        .target(name: "CoveMedia"),
        .target(name: "CoveExport"),
        .target(name: "CoveDevices"),
        .target(name: "CoveControls"),
        .target(name: "CoveNotify"),
        .target(name: "CoveExtras"),
        .executableTarget(
            name: "Cove",
            dependencies: ["CoveSystem", "CoveCleaner", "CoveMedia", "CoveExport", "CoveDevices", "CoveControls", "CoveNotify", "CoveExtras"]
        ),
    ]
)
