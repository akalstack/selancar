// Signs the Gallery's list. scripts/gallery.py --sign runs it.
//   swift scripts/gallery-sign.swift <file with the private key> <list>
// Writes <list>.sig and prints the public key. The private key must never get into the repository.
import CryptoKit
import Foundation

guard CommandLine.arguments.count == 3 else { fatalError("Which key, and which list?") }
let (keyFile, list) = (URL(filePath: CommandLine.arguments[1]), URL(filePath: CommandLine.arguments[2]))
let secret = Data(base64Encoded: try String(contentsOf: keyFile, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines))
let key = try Curve25519.Signing.PrivateKey(rawRepresentation: secret ?? Data())
let signature = try key.signature(for: Data(contentsOf: list)).base64EncodedString()
try Data(signature.utf8).write(to: URL(filePath: list.path + ".sig"))
print(key.publicKey.rawRepresentation.base64EncodedString())
