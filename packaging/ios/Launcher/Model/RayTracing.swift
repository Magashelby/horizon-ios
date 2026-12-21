import Foundation
import Metal

/// The Hardware Ray Tracing switch, as the engine understands it. The engine asks Metal for ray queries only
/// when the shader pack picked at startup declares `[ray_tracing]` (crates/horizon-client-render/src/gfx/rt/query.rs),
/// so the switch installs and picks the bundled `iphone_rt` pack before the engine opens its GPU device.
enum RayTracing {
    /// The pack's folder in this bundle and in `Documents/shaderpacks`, and the engine's name for it.
    static let pack = "iphone_rt"
    static let packKey = "horizon:iphone_rt"
    private static let variable = "HORIZON_RAY_TRACING"

    /// Apple9 (A17 Pro) is the first family that traces in hardware: older ones offer the same API in software,
    /// too slow for a ray per pixel. iOS 18 is the engine's own minimum for ray queries.
    static let isSupported: Bool = {
        guard #available(iOS 18.0, *), let device = MTLCreateSystemDefaultDevice() else { return false }
        return device.supportsFamily(.apple9) && device.supportsRaytracing && device.supportsRaytracingFromRender
    }()

    /// The switch as LauncherStore last saved it.
    static var isEnabled: Bool {
        guard let data = UserDefaults.standard.data(forKey: "launchSettings"),
              let saved = try? JSONDecoder().decode(LaunchSettings.self, from: data) else {
            return LaunchSettings().rayTracing
        }
        return saved.rayTracing
    }

    /// `0` keeps rays off whatever pack is picked. On leaves the variable unset, so the pack decides: `1` would
    /// build the ray tracing scene even with no pack that reads it. Written only on a change, because the
    /// engine's threads read the environment too.
    static func applyEnvironment(enabled: Bool) {
        let current = getenv(variable).map { String(cString: $0) }
        if enabled {
            if current == "0" { unsetenv(variable) }
        } else if current != "0" {
            setenv(variable, "0", 1)
        }
    }

    /// Called before every start of the engine. A shader pack the player picked is never replaced.
    @MainActor
    static func prepare() async {
        let enabled = isEnabled
        applyEnvironment(enabled: enabled)
        guard isSupported else { return }
        guard enabled else {
            // The engine clears the selection only if this pack is the one selected.
            await select(false)
            return
        }
        do { try install() } catch {
            Diagnostics.record("Ray tracing pack not installed: \(error.localizedDescription)")
            return
        }
        let status = await Bridge.send("shader-pack-status")
        guard status.error == nil, status["selected"] as? String == nil else { return }
        // The engine turned the pack off itself after it failed: don't pick it again until the next app start.
        if let failed = (status["last_disabled"] as? [String: Any])?["pack"] as? String,
           failed == pack || failed == packKey { return }
        await select(true)
    }

    @MainActor
    private static func select(_ enabled: Bool) async {
        _ = await Bridge.send(#"shader-pack-set {"name":"\#(pack)","enabled":\#(enabled)}"#)
    }

    /// Copies the bundled pack into the game's folder, when it isn't there or an update changed it.
    private static func install() throws {
        let files = FileManager.default
        guard let source = Kit.bundle.url(forResource: pack, withExtension: nil) else {
            throw CocoaError(.fileNoSuchFile)
        }
        let folder = PackKind.shader.folder
        let destination = folder.appendingPathComponent(pack)
        guard !files.contentsEqual(atPath: source.path, andPath: destination.path) else { return }
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        // The engine skips names that start with a dot, so it never reads a partial copy.
        let staged = folder.appendingPathComponent(".\(pack)-\(UUID().uuidString)")
        defer { try? files.removeItem(at: staged) }
        try files.copyItem(at: source, to: staged)
        if files.fileExists(atPath: destination.path) { try files.removeItem(at: destination) }
        try files.moveItem(at: staged, to: destination)
    }
}
