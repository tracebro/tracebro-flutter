// swift-tools-version: 5.9
import PackageDescription

// Offline host tests for the Foundation-only logic. The Flutter 3.41 default
// template uses CocoaPods for the iOS plugin itself (tracebro_native.podspec).
let package = Package(
  name: "TracebroNativeCore",
  platforms: [.macOS(.v13)],
  targets: [
    .target(name: "TracebroNativeCore", path: "Classes",
            exclude: ["TracebroNativePlugin.swift"]),
    .testTarget(name: "TracebroNativeCoreTests", dependencies: ["TracebroNativeCore"], path: "Tests"),
  ]
)
