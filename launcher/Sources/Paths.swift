// Where Kepler Games finds its bundled components and keeps its data.

import Foundation

enum Paths {
	static let home = FileManager.default.homeDirectoryForCurrentUser.path

	// Bundled components (Contents/Resources of the app). KEPLER_RESOURCES overrides it for development.
	static let resources = ProcessInfo.processInfo.environment["KEPLER_RESOURCES"] ?? (Bundle.main.resourcePath ?? ".")
	static let wineRoot = resources + "/wine"
	static let wineBin = wineRoot + "/bin"
	static let wineLib = wineRoot + "/lib"
	static let wine = wineBin + "/wine"
	static let wineserver = wineBin + "/wineserver"
	/// Wine opens gnutls, freetype, SDL2 and the Vulkan loader with dlopen; they live in wine/lib.
	static let dyldFallback = wineLib + ":/usr/lib"
	static let icd = resources + "/moltenvk/MoltenVK_icd.json"
	static let dxvk = resources + "/dxvk"
	static let tools = resources + "/tools"
	static let webhelperWrapper = tools + "/steamwebhelper-wrap.exe"
	static let nvapiStub = tools + "/nvapi.dll"
	static let reaperScript = tools + "/wine-reaper.sh"

	// User data.
	static let support = home + "/Library/Application Support/KeplerGames"
	static let gamesFile = support + "/games.json"
	static let icons = support + "/icons"
	static let confs = support + "/dxvk"
	static let logs = home + "/Library/Logs/Kepler Games"
	static let defaultPrefix = support + "/prefix"

	// The Wine prefix, chosen in the setup assistant.
	static var prefix: String { Config.prefixPath ?? defaultPrefix }
	static var driveC: String { prefix + "/drive_c" }
	static var steamDir: String { driveC + "/Program Files (x86)/Steam" }
	static var steamExe: String { steamDir + "/Steam.exe" }
	/// The installer only puts Steam's bootstrapper in place; the client (steamui.dll and the rest) comes on first start.
	static var steamClientReady: Bool { FileManager.default.fileExists(atPath: steamDir + "/steamui.dll") }
	static var steamApps: String { steamDir + "/steamapps" }

	static func isPrefix(_ path: String) -> Bool {
		let fm = FileManager.default
		return fm.fileExists(atPath: path + "/drive_c") && fm.fileExists(atPath: path + "/system.reg")
	}
}

/// Settings kept in UserDefaults.
enum Config {
	private static let d = UserDefaults.standard

	static var prefixPath: String? {
		get { d.string(forKey: "prefixPath") }
		set { d.set(newValue, forKey: "prefixPath") }
	}

	/// Windows programs get the display's full Retina resolution and 200% scaling (prefix-wide in Wine).
	static var retina: Bool {
		get { d.object(forKey: "retina") as? Bool ?? true }
		set { d.set(newValue, forKey: "retina") }
	}

	/// ⌘ reaches Windows programs as Ctrl, so ⌘C/⌘V copy and paste; Option stays Alt.
	static var commandIsCtrl: Bool {
		get { d.object(forKey: "commandIsCtrl") as? Bool ?? true }
		set { d.set(newValue, forKey: "commandIsCtrl") }
	}

	/// True once the setup assistant has finished for the current prefix.
	static var isSetUp: Bool {
		get { d.bool(forKey: "setupDone") && Paths.isPrefix(Paths.prefix) }
		set { d.set(newValue, forKey: "setupDone") }
	}
}
