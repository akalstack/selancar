// Makes the pair of keys that updates are signed with, without touching the Keychain.
//   swift scripts/update-key.swift <new file for the private key>
// Prints the public key. The file must never get into the repository or anywhere else.
import CryptoKit
import Foundation

guard CommandLine.arguments.count == 2 else { fatalError("Where should the private key go?") }
let file = URL(filePath: CommandLine.arguments[1])
guard !FileManager.default.fileExists(atPath: file.path) else { fatalError("There is a file already.") }
let key = Curve25519.Signing.PrivateKey()
let text = Data(key.rawRepresentation.base64EncodedString().utf8)
guard FileManager.default.createFile(atPath: file.path, contents: text, attributes: [.posixPermissions: 0o600]) else {
    fatalError("The file could not be written.")
}
print(key.publicKey.rawRepresentation.base64EncodedString())
