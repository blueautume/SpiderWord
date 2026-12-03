// swift-tools-version: 5.9
import PackageDescription

// Unmodified runtimes/ios/native/onnxruntime.xcframework.zip from the official
// Microsoft.ML.OnnxRuntime 1.32.0 NuGet package (SHA-256 of the inner archive):
// 339162cb352a4220321548b8387bc753e1b845633106c8c9cb9791ef2668b65e
let package = Package(
    name: "ONNXRuntime",
    platforms: [.iOS(.v17)],
    products: [.library(name: "onnxruntime", targets: ["onnxruntime"])],
    targets: [.binaryTarget(name: "onnxruntime", path: "onnxruntime.xcframework.zip")]
)
