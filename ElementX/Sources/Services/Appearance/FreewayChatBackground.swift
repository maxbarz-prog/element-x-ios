//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

/// The pattern drawn behind the messages of a chat. The doodles that ship with the app are used
/// until the Freeway website publishes another background, which is then downloaded and kept.
@Observable
final class FreewayChatBackground {
    static let shared = FreewayChatBackground()
    
    /// How the background looks in one colour scheme.
    struct Style {
        static let bundledLight = Style(tile: nil, base: Color(red: 251 / 255, green: 249 / 255, blue: 246 / 255), opacity: 0.28)
        static let bundledDark = Style(tile: nil, base: Color(red: 11 / 255, green: 11 / 255, blue: 11 / 255), opacity: 0.5)
        
        /// The downloaded tile, sized in points; `nil` for the tile that ships with the app.
        let tile: UIImage?
        let base: Color
        let opacity: Double
    }
    
    private(set) var light = Style.bundledLight
    private(set) var dark = Style.bundledDark
    
    /// The version of the downloaded background in use; `nil` while the bundled one is.
    @ObservationIgnored private var version: Int?
    @ObservationIgnored private var isRefreshing = false
    
    private nonisolated struct Configuration: Decodable {
        struct Scheme: Decodable {
            let tile: String
            let base: String
            let opacity: Double
        }
        
        let version: Int
        let tilePoints: Double
        let light: Scheme
        let dark: Scheme
        
        enum CodingKeys: String, CodingKey {
            case version
            case tilePoints = "tile_points"
            case light
            case dark
        }
    }
    
    private static let configurationAddress = "https://freewaychat.com/app/chat-background.json"
    private static let allowedHosts: Set<String> = ["freewaychat.com", "chat.freewaychat.com"]
    private static let maximumTileBytes = 3 * 1024 * 1024
    private static let maximumTilePixels: CGFloat = 4096
    private static let checkInterval: TimeInterval = 24 * 60 * 60
    private static let lastCheckKey = "freewayChatBackgroundLastCheck"
    
    private static let directoryURL = URL.cachesDirectory.appending(path: "FreewayChatBackground")
    private static let configurationURL = directoryURL.appending(path: "chat-background.json")
    private static let lightTileURL = directoryURL.appending(path: "light.png")
    private static let darkTileURL = directoryURL.appending(path: "dark.png")
    
    private init() {
        // Read from disk straight away so that the first chat opened shows the right background.
        guard let data = try? Data(contentsOf: Self.configurationURL),
              let configuration = try? JSONDecoder().decode(Configuration.self, from: data),
              let lightData = try? Data(contentsOf: Self.lightTileURL),
              let darkData = try? Data(contentsOf: Self.darkTileURL),
              let lightStyle = Self.style(for: configuration.light, tileData: lightData, tilePoints: configuration.tilePoints),
              let darkStyle = Self.style(for: configuration.dark, tileData: darkData, tilePoints: configuration.tilePoints) else {
            return
        }
        light = lightStyle
        dark = darkStyle
        version = configuration.version
    }
    
    /// Asks the website, at most once a day, whether the background has changed. Any failure keeps the current one.
    func refresh() async {
        let defaults = UserDefaults.standard
        let now = Date().timeIntervalSince1970
        let lastCheck = defaults.double(forKey: Self.lastCheckKey)
        guard !isRefreshing,
              now - lastCheck >= Self.checkInterval || now < lastCheck,
              let url = URL(string: Self.configurationAddress) else {
            return
        }
        isRefreshing = true
        defer { isRefreshing = false }
        
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        request.cachePolicy = .reloadIgnoringLocalCacheData
        guard let result = try? await URLSession.shared.data(for: request),
              (result.1 as? HTTPURLResponse)?.statusCode == 200,
              let object = try? JSONSerialization.jsonObject(with: result.0) as? [String: Any] else {
            return
        }
        defaults.set(now, forKey: Self.lastCheckKey)
        
        if (object["default"] as? Bool) == true || (object["version"] as? Int) == 0 {
            useBundledBackground()
            return
        }
        
        guard let configuration = try? JSONDecoder().decode(Configuration.self, from: result.0),
              configuration.version != version else {
            return
        }
        
        guard let lightData = await tileData(at: configuration.light.tile),
              let darkData = await tileData(at: configuration.dark.tile),
              let lightStyle = Self.style(for: configuration.light, tileData: lightData, tilePoints: configuration.tilePoints),
              let darkStyle = Self.style(for: configuration.dark, tileData: darkData, tilePoints: configuration.tilePoints) else {
            // The new background couldn't be fetched, try again the next time the app starts.
            defaults.removeObject(forKey: Self.lastCheckKey)
            MXLog.error("Failed loading the new chat background.")
            return
        }
        
        do {
            let fileManager = FileManager.default
            // Out with the old configuration first, so that it is never read alongside the new tiles.
            try? fileManager.removeItem(at: Self.directoryURL)
            try fileManager.createDirectory(at: Self.directoryURL, withIntermediateDirectories: true)
            try lightData.write(to: Self.lightTileURL, options: .atomic)
            try darkData.write(to: Self.darkTileURL, options: .atomic)
            try result.0.write(to: Self.configurationURL, options: .atomic)
        } catch {
            // Shown for now, and fetched again the next time the app starts.
            try? FileManager.default.removeItem(at: Self.directoryURL)
            defaults.removeObject(forKey: Self.lastCheckKey)
            MXLog.error("Failed storing the new chat background: \(error)")
        }
        
        light = lightStyle
        dark = darkStyle
        version = configuration.version
        MXLog.info("Using chat background version \(configuration.version).")
    }
    
    // MARK: - Private
    
    private func useBundledBackground() {
        try? FileManager.default.removeItem(at: Self.directoryURL)
        guard version != nil else { return }
        light = .bundledLight
        dark = .bundledDark
        version = nil
    }
    
    /// Downloads a tile, only over HTTPS from Freeway's own hosts and only up to the size limit.
    private func tileData(at address: String) async -> Data? {
        guard let url = URL(string: address), Self.isAllowed(url) else {
            return nil
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        guard let result = try? await URLSession.shared.data(for: request),
              let response = result.1 as? HTTPURLResponse,
              response.statusCode == 200,
              let finalURL = response.url,
              Self.isAllowed(finalURL), // In case of a redirect.
              result.0.count <= Self.maximumTileBytes else {
            return nil
        }
        return result.0
    }
    
    private static func isAllowed(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host() else {
            return false
        }
        return allowedHosts.contains(host.lowercased())
    }
    
    private static func style(for scheme: Configuration.Scheme, tileData: Data, tilePoints: Double) -> Style? {
        guard let base = color(hex: scheme.base),
              let pixels = UIImage(data: tileData),
              pixels.cgImage != nil,
              (1...maximumTilePixels).contains(pixels.size.width),
              (1...maximumTilePixels).contains(pixels.size.height) else {
            return nil
        }
        // A scale that makes the image, whatever its resolution, exactly one tile wide in points.
        let points = min(max(tilePoints, 100), 800)
        guard let tile = UIImage(data: tileData, scale: pixels.size.width / points) else {
            return nil
        }
        return Style(tile: tile, base: base, opacity: min(max(scheme.opacity, 0), 1))
    }
    
    /// Parses `#RRGGBB`.
    private static func color(hex: String) -> Color? {
        guard hex.count == 7, hex.hasPrefix("#"), let value = UInt32(hex.dropFirst(), radix: 16) else {
            return nil
        }
        return Color(red: Double((value >> 16) & 0xFF) / 255,
                     green: Double((value >> 8) & 0xFF) / 255,
                     blue: Double(value & 0xFF) / 255)
    }
}
