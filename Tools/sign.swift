// The update key and the signed update file. Used by Tools/release.sh.
// sign key <file>            makes the key once and prints its public half
// sign write <file> <zip> <version> <system> <out>
import CryptoKit
import Foundation
let a = CommandLine.arguments, fm = FileManager.default
let file = URL(fileURLWithPath: a[2])
if a[1] == "key", !fm.fileExists(atPath: file.path) {
    try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    guard fm.createFile(atPath: file.path, contents: Data(Curve25519.Signing.PrivateKey().rawRepresentation.base64EncodedString().utf8), attributes: [.posixPermissions: 0o600]) else { fatalError("cannot write the key") }
}
let key = try Curve25519.Signing.PrivateKey(rawRepresentation: Data(base64Encoded: String(contentsOf: file, encoding: .utf8))!)
if a[1] == "key" { print(key.publicKey.rawRepresentation.base64EncodedString()) } else {
    struct Release: Codable { var version, sha256, system: String }
    struct Signed: Codable { var release, signature: Data }
    let sum = SHA256.hash(data: try Data(contentsOf: URL(fileURLWithPath: a[3]))).map { String(format: "%02x", $0) }.joined()
    let r = try JSONEncoder().encode(Release(version: a[4], sha256: sum, system: a[5]))
    try JSONEncoder().encode(Signed(release: r, signature: key.signature(for: r))).write(to: URL(fileURLWithPath: a[6]))
}
