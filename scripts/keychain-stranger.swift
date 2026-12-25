import Foundation
import Security

// Another program of the same person, for scripts/check-keychain.sh. It tries to read, change, delete and add in the part of
// the Keychain that belongs to Selancar. Only the made-up entry of the check is ever named.
//   keychain-stranger <group>
let place: [CFString: Any] = [
    kSecClass: kSecClassGenericPassword, kSecAttrService: "com.akalstack.selancar.check", kSecAttrAccount: "made-up",
    kSecUseDataProtectionKeychain: true,
]
let named = place.merging([kSecAttrAccessGroup: CommandLine.arguments[1]]) { $1 }
var isOut = true

func says(_ what: String, _ status: OSStatus) {
    print(status == errSecSuccess ? "GOT IN" : "refused", what, status)
    if status == errSecSuccess { isOut = false }
}
var found: CFTypeRef?
for (what, query) in [("read", named), ("read without naming the group", place)] {
    says(what, SecItemCopyMatching(query.merging([kSecReturnData: true]) { $1 } as CFDictionary, &found))
}
says("change", SecItemUpdate(named as CFDictionary, [kSecValueData: Data("Storm".utf8)] as CFDictionary))
says("delete", SecItemDelete(named as CFDictionary))
says(
    "add",
    SecItemAdd(
        named.merging([kSecValueData: Data("Storm".utf8), kSecAttrAccount: "made-up too"]) { $1 } as CFDictionary, nil))
exit(isOut ? 0 : 1)
