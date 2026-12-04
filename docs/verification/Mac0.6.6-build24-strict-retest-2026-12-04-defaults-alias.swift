import Foundation
import CryptoKit
@main struct DefaultsAlias {
 static func main() {
 for path in ["/tmp/qingyue-strict-retest-3a1a4559-e503-431b-b6b0-bfa74f146d4c/Support", "/private/tmp/qingyue-strict-retest-3a1a4559-e503-431b-b6b0-bfa74f146d4c/Support"] {
 let url = ReaderDefaults.resolvedSupportDirectory(URL(fileURLWithPath:path,isDirectory:true))!
 let name = ReaderDefaults.suiteName(for:url)
 let values = ReaderDefaults.make(supportDirectory:url)
 print("INPUT \(path)\nRESOLVED \(url.path)\nSUITE \(name)\nFOLLOW \(String(describing: values.object(forKey: "followSystemAppearance"))) DARK \(String(describing: values.object(forKey: "dark")))")
 }
 }
}
