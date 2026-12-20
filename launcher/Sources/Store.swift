// Game list, Steam library import and launching.

import AppKit

// MARK: - Model

struct Game: Codable, Identifiable, Hashable {
	var id: String
	var name: String
	var exe: String					// macOS path of the .exe
	var args: [String] = []
	var isSteamClient = false
	var steamAppId: String? = nil		// the game needs the Steam client running
	var hud = true
	var compilerHud = true
	var metalHud = false
	var vsync = true
	var asyncShaders = true
	var fastShaderCompile = true
	var fl111 = true
	var retina = true					// full Retina resolution (DPI-aware); off: scaled up from half
	var extraEnv: [String: String] = [:]

	init(id: String, name: String, exe: String) { self.id = id; self.name = name; self.exe = exe }

	init(from decoder: Decoder) throws {
		let c = try decoder.container(keyedBy: CodingKeys.self)
		id = try c.decode(String.self, forKey: .id)
		name = try c.decode(String.self, forKey: .name)
		exe = try c.decode(String.self, forKey: .exe)
		args = try c.decodeIfPresent([String].self, forKey: .args) ?? []
		isSteamClient = try c.decodeIfPresent(Bool.self, forKey: .isSteamClient) ?? false
		steamAppId = try c.decodeIfPresent(String.self, forKey: .steamAppId)
		hud = try c.decodeIfPresent(Bool.self, forKey: .hud) ?? true
		compilerHud = try c.decodeIfPresent(Bool.self, forKey: .compilerHud) ?? true
		metalHud = try c.decodeIfPresent(Bool.self, forKey: .metalHud) ?? false
		vsync = try c.decodeIfPresent(Bool.self, forKey: .vsync) ?? true
		asyncShaders = try c.decodeIfPresent(Bool.self, forKey: .asyncShaders) ?? true
		fastShaderCompile = try c.decodeIfPresent(Bool.self, forKey: .fastShaderCompile) ?? true
		fl111 = try c.decodeIfPresent(Bool.self, forKey: .fl111) ?? true
		retina = try c.decodeIfPresent(Bool.self, forKey: .retina) ?? true
		extraEnv = try c.decodeIfPresent([String: String].self, forKey: .extraEnv) ?? [:]
	}

	var exeName: String { (exe as NSString).lastPathComponent }
	var logPath: String { Paths.logs + "/\(id).log" }
}

// MARK: - Store

@MainActor
final class Store: ObservableObject {
	@Published var games: [Game] = []
	@Published var running: Set<String> = []
	@Published var status = ""
	@Published var icons: [String: NSImage] = [:]
	private var timer: Timer?
	private var idleTicks = 0

	init() {
		try? FileManager.default.createDirectory(atPath: Paths.icons, withIntermediateDirectories: true)
		try? FileManager.default.createDirectory(atPath: Paths.confs, withIntermediateDirectories: true)
		try? FileManager.default.createDirectory(atPath: Paths.logs, withIntermediateDirectories: true)
		load()
		for g in games { loadIcon(g) }
		// Poll every 3 s while the window is in front or a game runs, otherwise every 30 s.
		timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
			Task { @MainActor in
				guard let self else { return }
				self.idleTicks += 1
				if NSApp.isActive || !self.running.isEmpty || self.idleTicks >= 10 {
					self.idleTicks = 0
					self.refreshRunning()
				}
			}
		}
		timer?.tolerance = 1
		refreshRunning()
	}

	// Persistence

	func load() {
		guard let data = FileManager.default.contents(atPath: Paths.gamesFile),
			  let list = try? JSONDecoder().decode([Game].self, from: data) else { return }
		games = list
	}

	func save() {
		let enc = JSONEncoder()
		enc.outputFormatting = [.prettyPrinted, .sortedKeys]
		if let data = try? enc.encode(games) { try? data.write(to: URL(fileURLWithPath: Paths.gamesFile)) }
	}

	/// Adds the Steam client tile (if Steam is installed) and the installed Steam games.
	func seed() {
		if !games.contains(where: { $0.isSteamClient }) && FileManager.default.fileExists(atPath: Paths.steamExe) {
			var steam = Game(id: "steam", name: "Steam", exe: Paths.steamExe)
			steam.isSteamClient = true
			games.insert(steam, at: 0)
			loadIcon(steam)
		}
		importSteamGames(announce: false)
		save()
	}

	/// Called when the setup assistant finishes or the prefix changes.
	func prefixChanged() {
		load()
		seed()
		for g in games { loadIcon(g) }
		refreshRunning()
	}

	/// Keeps the prefix's DXVK in step with the one bundled in the app (after an app update).
	func refreshDXVKIfNeeded() {
		guard Config.isSetUp, !Wine.dxvkIsCurrent else { return }
		do { try Wine.installDXVK(); status = "DXVK updated to \(Wine.bundledDXVKVersion)" }
		catch { status = "Could not update DXVK: \(error.localizedDescription)" }
	}

	/// Brings the prefix's Retina and keyboard settings in line with the app's (new prefix, app update, toggles).
	func refreshMacDriverIfNeeded() {
		guard Config.isSetUp, !Wine.macDriverIsCurrent else { return }
		Task {
			do { try await Wine.applyMacDriverSettings(log: Paths.logs + "/settings.log") }
			catch { status = "Could not change the display settings: \(error.localizedDescription)" }
		}
	}

	// Steam library import

	func importSteamGames(announce: Bool = true) {
		let fm = FileManager.default
		guard let files = try? fm.contentsOfDirectory(atPath: Paths.steamApps) else { return }
		var added = 0
		for f in files where f.hasPrefix("appmanifest_") && f.hasSuffix(".acf") {
			guard let text = try? String(contentsOfFile: Paths.steamApps + "/" + f, encoding: .utf8) else { continue }
			func field(_ key: String) -> String? {
				let rx = try! NSRegularExpression(pattern: "\"\(key)\"\\s+\"([^\"]*)\"")
				guard let m = rx.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
					  let r = Range(m.range(at: 1), in: text) else { return nil }
				return String(text[r])
			}
			guard let appid = field("appid"), let name = field("name"), let dir = field("installdir"),
				  field("StateFlags") == "4", appid != "228980" else { continue }
			let root = Paths.steamApps + "/common/" + dir
			let launched = Self.steamLaunchedExe(appid: appid) ?? Self.goldSrcLaunch(appid: appid, root: root)
			if let i = games.firstIndex(where: { $0.steamAppId == appid }) {
				// Earlier imports could pick a dedicated server (hlds.exe and the like): repair those.
				if Self.isServerExe(games[i].exe), let launched, !Self.isServerExe(launched.exe) {
					games[i].exe = launched.exe
					games[i].args = launched.args
					added += 1
				}
				continue
			}
			guard let exe = launched?.exe ?? Self.guessExe(in: root, hint: dir) else { continue }
			var g = Game(id: "steam-\(appid)", name: name, exe: exe)
			g.steamAppId = appid
			if let launched { g.args = launched.args }
			games.append(g)
			loadIcon(g)
			added += 1
		}
		save()
		if announce { status = added > 0 ? "Added or fixed from Steam: \(added)" : "No new installed Steam games" }
	}

	/// GoldSrc games all live in the Half-Life folder and run as hl.exe with their mod folder.
	static let goldSrcMods = ["10": "cstrike", "20": "tfc", "30": "dod", "40": "dmc", "50": "gearbox",
							  "60": "ricochet", "70": "valve", "80": "czero", "130": "bshift"]
	static func goldSrcLaunch(appid: String, root: String) -> (exe: String, args: [String])? {
		guard let mod = goldSrcMods[appid], FileManager.default.fileExists(atPath: root + "/hl.exe") else { return nil }
		return (root + "/hl.exe", appid == "70" ? [] : ["-game", mod])
	}

	static let serverExe = try! NSRegularExpression(pattern: "^(hlds|hltv|srcds|.*dedicated.*|.*server.*)\\.exe$", options: .caseInsensitive)
	static func isServerExe(_ path: String) -> Bool {
		let name = (path as NSString).lastPathComponent
		return serverExe.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)) != nil
	}

	/// The exe and arguments Steam itself last started for this app, from Steam's gameprocess_log.txt.
	/// Lines look like: AppID 4000 adding PID 2792 as a tracked process ""C:\\...\\gmod.exe" -steam", ...
	/// A launch adds several processes in a row (the game, then its children); the first one is what Steam ran.
	static func steamLaunchedExe(appid: String) -> (exe: String, args: [String])? {
		guard let log = try? String(contentsOfFile: Paths.steamDir + "/logs/gameprocess_log.txt", encoding: .utf8) else { return nil }
		let rx = try! NSRegularExpression(pattern: "adding PID \\d+ as a tracked process \"\"[Cc]:\\\\([^\"]+\\.exe)\"([^\"]*)\"")
		var found: (String, [String])? = nil
		var prevAdding = false
		for line in log.components(separatedBy: .newlines) where line.contains("AppID \(appid) ") {
			let m = rx.firstMatch(in: line, range: NSRange(line.startIndex..., in: line))
			if let m, !prevAdding, let r = Range(m.range(at: 1), in: line), let a = Range(m.range(at: 2), in: line) {
				let path = Paths.driveC + "/" + line[r].replacingOccurrences(of: "\\", with: "/")
				if FileManager.default.fileExists(atPath: path) { found = (path, line[a].split(separator: " ").map(String.init)) }
			}
			prevAdding = m != nil
		}
		return found
	}

	static func guessExe(in root: String, hint: String) -> String? {
		let fm = FileManager.default
		let skip = try! NSRegularExpression(pattern: "unins|crash|redist|setup|vcredist|dxsetup|benchmarktool|dotnet|helper|launcherpatcher|easyanticheat|be_service", options: .caseInsensitive)
		var candidates: [(path: String, size: Int)] = []
		guard let en = fm.enumerator(atPath: root) else { return nil }
		while let rel = en.nextObject() as? String {
			if rel.components(separatedBy: "/").count > 3 { en.skipDescendants(); continue }
			guard rel.lowercased().hasSuffix(".exe") else { continue }
			let name = (rel as NSString).lastPathComponent
			if skip.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)) != nil || isServerExe(name) { continue }
			let path = root + "/" + rel
			let size = (try? fm.attributesOfItem(atPath: path)[.size] as? Int) ?? 0
			candidates.append((path, size))
		}
		let norm = { (s: String) in s.lowercased().filter { $0.isLetter || $0.isNumber } }
		let h = norm(hint)
		if let m = candidates.first(where: {
			let n = norm(((($0.path as NSString).lastPathComponent) as NSString).deletingPathExtension)
			return !n.isEmpty && (h.contains(n) || n.contains(h))
		}) { return m.path }
		// Tools usually live in bin/ or similar; the game exe is normally in the install root.
		let top = candidates.filter { !$0.path.dropFirst(root.count + 1).contains("/") }
		return (top.isEmpty ? candidates : top).max(by: { $0.size < $1.size })?.path
	}

	// Adding a game

	func addExe(_ url: URL) {
		let path = url.path
		var name = url.deletingPathExtension().lastPathComponent
		var appid: String? = nil
		if let r = path.range(of: "/steamapps/common/") {
			let dir = path[r.upperBound...].split(separator: "/").first.map(String.init) ?? ""
			if let files = try? FileManager.default.contentsOfDirectory(atPath: Paths.steamApps) {
				for f in files where f.hasPrefix("appmanifest_") {
					guard let t = try? String(contentsOfFile: Paths.steamApps + "/" + f, encoding: .utf8),
						  t.contains("\"installdir\"\t\t\"\(dir)\"") else { continue }
					appid = f.replacingOccurrences(of: "appmanifest_", with: "").replacingOccurrences(of: ".acf", with: "")
					if let m = t.range(of: "\"name\"\t\t\"") , let e = t[m.upperBound...].firstIndex(of: "\"") {
						name = String(t[m.upperBound..<e])
					}
				}
			}
		}
		var id = name.lowercased().filter { $0.isLetter || $0.isNumber }
		if id.isEmpty { id = "game" }
		while games.contains(where: { $0.id == id }) { id += "-2" }
		var g = Game(id: id, name: name, exe: path)
		g.steamAppId = appid
		games.append(g)
		loadIcon(g)
		save()
		status = "Added: \(name)"
	}

	func remove(_ g: Game) {
		games.removeAll { $0.id == g.id }
		try? FileManager.default.removeItem(atPath: Paths.icons + "/\(g.id).png")
		icons[g.id] = nil
		save()
	}

	func update(_ g: Game) {
		if let i = games.firstIndex(where: { $0.id == g.id }) { games[i] = g; save() }
	}

	// Icons

	func loadIcon(_ g: Game) {
		let cache = Paths.icons + "/\(g.id).png"
		if let img = NSImage(contentsOfFile: cache) { icons[g.id] = img; return }
		guard let img = PEIcon.extract(from: g.exe) else { return }
		icons[g.id] = img
		if let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
		   let png = rep.representation(using: .png, properties: [:]) {
			try? png.write(to: URL(fileURLWithPath: cache))
		}
	}

	// Running state

	func refreshRunning() {
		let list = games
		DispatchQueue.global(qos: .utility).async {
			let ps = ProcessList.commandLines()
			var set = Set<String>()
			for g in list where ps.contains(g.exeName) { set.insert(g.id) }
			DispatchQueue.main.async { if self.running != set { self.running = set } }
		}
	}

	var steamRunning: Bool { ProcessList.commandLines().localizedCaseInsensitiveContains("steam.exe") }

	// Launching

	func environment(for g: Game) -> [String: String] {
		var env = Wine.baseEnvironment()
		env["DXVK_ASYNC"] = g.asyncShaders ? "1" : "0"
		env["DXVK_GPLASYNCCACHE"] = g.asyncShaders ? "1" : "0"
		env["DXVK_CONFIG_FILE"] = writeDXVKConfig(g)
		env["DXVK_LOG_PATH"] = Paths.logs
		env["DXVK_LOG_LEVEL"] = "warn"
		env["MVK_CONFIG_LOG_LEVEL"] = "1"
		env["MVK_CONFIG_SHOULD_MAXIMIZE_CONCURRENT_COMPILATION"] = g.fastShaderCompile ? "1" : "0"
		var hudItems: [String] = []
		if g.hud { hudItems += ["devinfo", "fps"] }
		if g.compilerHud { hudItems.append("compiler") }
		if !hudItems.isEmpty { env["DXVK_HUD"] = hudItems.joined(separator: ",") } else { env.removeValue(forKey: "DXVK_HUD") }
		if g.metalHud { env["MTL_HUD_ENABLED"] = "1" } else { env.removeValue(forKey: "MTL_HUD_ENABLED") }
		if g.fl111 { env["MVK_KEPLER_ADVERTISE_FL111"] = "1" } else { env.removeValue(forKey: "MVK_KEPLER_ADVERTISE_FL111") }
		for (k, v) in g.extraEnv { env[k] = v }
		// msync cannot be overridden per game: all processes on the wineserver must agree on it.
		env["WINEMSYNC"] = "1"
		return env
	}

	func writeDXVKConfig(_ g: Game) -> String {
		var text = "dxvk.enableAsync = \(g.asyncShaders ? "True" : "False")\n"
		text += "dxvk.gplAsyncCache = \(g.asyncShaders ? "True" : "False")\n"
		let threads = g.fastShaderCompile ? max(2, ProcessInfo.processInfo.activeProcessorCount) : 2
		text += "dxvk.numCompilerThreads = \(threads)\n"
		if !g.vsync { text += "dxgi.syncInterval = 0\n" }
		let path = Paths.confs + "/\(g.id).conf"
		try? text.write(toFile: path, atomically: true, encoding: .utf8)
		return path
	}

	func launch(_ g: Game) {
		if g.isSteamClient {
			startSteam(g, extraArgs: [])
			status = "Opening Steam…"
			return
		}
		guard FileManager.default.fileExists(atPath: g.exe) else { status = "File not found: \(g.exe)"; return }
		status = "Starting \(g.name)…"
		let steamGame = steamClient
		Task.detached { [weak self] in
			guard let self else { return }
			if let appid = g.steamAppId {
				// Without steam_appid.txt Steam games restart themselves through the Steam client.
				let dir = (g.exe as NSString).deletingLastPathComponent
				let idFile = dir + "/steam_appid.txt"
				if !FileManager.default.fileExists(atPath: idFile) { try? appid.write(toFile: idFile, atomically: true, encoding: .utf8) }
				if await !self.isSteamUp() {
					await MainActor.run { self.status = "Starting Steam in the background for \(g.name)…" }
					await MainActor.run { self.startSteam(steamGame ?? Game(id: "steam", name: "Steam", exe: ""), extraArgs: ["-silent"]) }
					for _ in 0..<60 {
						try? await Task.sleep(nanoseconds: 1_000_000_000)
						if ProcessList.commandLines().contains("steamwebhelper") { break }
					}
					try? await Task.sleep(nanoseconds: 10_000_000_000)
				}
			}
			if Config.retina { await Wine.setRetina(forExe: g.exeName, on: g.retina, log: g.logPath) }
			let env = await MainActor.run { self.environment(for: g) }
			do {
				try Shell.spawn(Paths.wine, [g.exeName] + Self.effectiveArgs(g), cwd: (g.exe as NSString).deletingLastPathComponent, env: env, log: g.logPath)
				await MainActor.run { self.status = "Running: \(g.name)" }
			} catch {
				await MainActor.run { self.status = "Could not start \(g.name): \(error.localizedDescription)" }
			}
		}
	}

	/// Unity's exclusive fullscreen shows only a grey window under Wine on macOS, so Unity games
	/// default to a borderless fullscreen window unless their arguments choose a window mode.
	nonisolated static func effectiveArgs(_ g: Game) -> [String] {
		let dir = (g.exe as NSString).deletingLastPathComponent
		let isUnity = FileManager.default.fileExists(atPath: dir + "/UnityPlayer.dll")
		let choosesMode = g.args.contains { $0.hasPrefix("-screen-fullscreen") || $0 == "-window-mode" || $0 == "-popupwindow" }
		return isUnity && !choosesMode ? g.args + ["-screen-fullscreen", "1", "-window-mode", "borderless"] : g.args
	}

	nonisolated func isSteamUp() async -> Bool { ProcessList.commandLines().localizedCaseInsensitiveContains("steam.exe") }

	var steamClient: Game? { games.first { $0.isSteamClient } }

	func startSteam(_ g: Game, extraArgs: [String]) {
		guard FileManager.default.fileExists(atPath: Paths.steamExe) else {
			status = "Steam is not installed in this prefix. Run the setup assistant to install it."
			return
		}
		// Web helpers left over from an earlier Steam session keep burning CPU.
		if !steamRunning { _ = Shell.output("/usr/bin/pkill", ["-f", "steamwebhelper_real"]) }
		Wine.installWebhelperWrapper()
		let env = environment(for: g)
		// -noverifyfiles keeps Steam from restoring its own web helper over the wrapper, but it also
		// stops the bootstrapper from downloading a missing client, so leave it out until there is one.
		let verify = Paths.steamClientReady ? ["-noverifyfiles"] : []
		let args = ["Steam.exe", "-cef-disable-sandbox", "-no-cef-sandbox"] + verify + extraArgs
		do {
			try Shell.spawn(Paths.wine, args, cwd: Paths.steamDir, env: env, log: Paths.logs + "/steam.log")
		} catch {
			status = "Could not start Steam: \(error.localizedDescription)"
		}
	}

	func stopAllWine() {
		Wine.killServer()
		status = "All Windows programs closed"
	}
}
