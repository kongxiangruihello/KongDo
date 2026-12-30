// swift-tools-version: 5.10
import PackageDescription
let package = Package(name: "KongDo", platforms: [.macOS("15.0")], targets: [
    .target(name:"KongDoUpdateKit"),
    .executableTarget(name:"KongDoUpdater",dependencies:["KongDoUpdateKit"]),
    .executableTarget(name:"KongDo", dependencies:["KongDoUpdateKit"])
])
