// swift-tools-version: 5.9
import PackageDescription

// iOS static libraries and headers from Microsoft.ML.OnnxRuntime 1.32.0 (NuGet).
// Each original iOS framework executable is an ar archive. Package it as libonnxruntime.a
// with xcodebuild -create-xcframework -library ... -headers ... so Xcode only links it.
// SHA-256 of the upstream runtimes/ios/native/onnxruntime.xcframework.zip:
// 339162cb352a4220321548b8387bc753e1b845633106c8c9cb9791ef2668b65e
let package = Package(
    name: "ONNXRuntime",
    platforms: [.iOS(.v17), .macOS("26.0")],
    products: [
        .library(name: "onnxruntime", targets: ["onnxruntime"]),
        .library(name: "onnxruntimeMac", targets: ["onnxruntimeMac"]),
    ],
    targets: [
        .binaryTarget(name: "onnxruntime", path: "onnxruntime.xcframework.zip"),
        // Native arm64 framework prepared from the same NuGet release by package-macos.py.
        .binaryTarget(name: "onnxruntimeMac", path: "onnxruntimeMac.xcframework.zip"),
    ]
)
