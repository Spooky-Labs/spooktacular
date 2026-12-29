/// Template names have a 63-character limit. The full digest is always checked on lookup.
enum OCIDigest {
    static func valid(_ digest: String) -> Bool {
        digest.wholeMatch(of: #/sha256:[a-f0-9]{64}/#) != nil
    }

    static func templateName(_ digest: String) -> String {
        "oci-" + digest.dropFirst(7).prefix(48)
    }
}
