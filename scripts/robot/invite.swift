// Invites for the test copy of Listy that scripts/robot/try.sh makes on GitHub's Macs. They're signed with a key that's made
// there for that run and thrown away with the Mac, so they open that copy and no other.
//   invite new KEYFILE                          makes the key, prints its public half
//   invite make KEYFILE RELEASE DAYS [MAC]      prints an invite that ends in that many days (less than 0: it has ended)
import CryptoKit
import Foundation

func url64(_ d: Data) -> String {
    d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
}
let a = CommandLine.arguments
guard a.count > 2 else { exit(2) }
let file = URL(fileURLWithPath: a[2])
if a[1] == "new" {
    let key = Curve25519.Signing.PrivateKey()
    try key.rawRepresentation.write(to: file)
    print(key.publicKey.rawRepresentation.base64EncodedString())
} else {
    let key = try Curve25519.Signing.PrivateKey(rawRepresentation: Data(contentsOf: file))
    let now = Int(Date().timeIntervalSince1970)
    var say: [String: Any] = ["i": "ROBOT2", "n": "Test Mac", "v": a[3], "t": now - 86_400 * 40, "x": now + 86_400 * (Int(a[4]) ?? 30)]
    if a.count > 5 { say["m"] = a[5] }
    let payload = try JSONSerialization.data(withJSONObject: say)
    print("LISTY1-" + url64(payload) + "." + url64(try key.signature(for: payload)))
}
