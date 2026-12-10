nonisolated enum Secrets {
    // Freeway sends no crash reports, analytics or bug reports anywhere.
    static let sentryDSN: String? = nil
    static let sentryRustDSN: String? = nil
    static let postHogHost: String? = nil
    static let postHogAPIKey: String? = nil
    static let rageshakeURL: String? = nil
    static let mapLibreAPIKey: String? = "your_key"

}