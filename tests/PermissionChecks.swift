import Foundation

@main
struct PermissionChecks {
    static func main() {
        func failure(_ text: String, requesting: Bool = true) -> HealthReadFailure {
            let error = NSError(domain: "SyntheticHealthError", code: 4,
                                userInfo: [NSLocalizedDescriptionKey: text])
            return HealthReadFailure.classify(error, requesting: requesting)
        }
        guard case .signing = failure("Missing com.apple.developer.healthkit entitlement"),
              case .signing = failure("Missing HealthKit entitlement", requesting: false),
              case .authorization(4) = failure("Invalid argument"),
              case .query(4) = failure("Device locked", requesting: false) else {
            fatalError("Health read failures must distinguish signing, requests and queries")
        }
        precondition(!failure("Synthetic private text").message.contains("Synthetic private text"))
        print("Permission checks passed")
    }
}
