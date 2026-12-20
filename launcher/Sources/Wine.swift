// Wine environment and prefix maintenance: DXVK, the Steam web helper wrapper, the idle-Wine reaper.

import Foundation

enum Wine {
	/// Environment shared by every Wine process of the prefix.
	static func baseEnvironment() -> [String: String] {
		var env = ProcessInfo.processInfo.environment
		env["PATH"] = Paths.wineBin + ":/usr/bin:/bin:/usr/sbin:/sbin"
		env["DYLD_FALLBACK_LIBRARY_PATH"] = Paths.dyldFallback
		env["WINEPREFIX"] = Paths.prefix
		env["WINEDEBUG"] = "-all"
		// DXVK's overrides live in the prefix's registry, not here: an override in the environment
		// would beat the per-program ones (Steam's web helper uses Wine's own D3D11).
		env["WINEDLLOVERRIDES"] = "mscoree,mshtml=;winemenubuilder.exe=d"
		env["VK_DRIVER_FILES"] = Paths.icd
		// msync is always on: every process on the prefix's wineserver must agree on it.
		env["WINEMSYNC"] = "1"
		return env
	}

	static func run(_ args: [String], cwd: String? = nil, extraEnv: [String: String] = [:], log: String) async -> Int32 {
		var env = baseEnvironment()
		for (k, v) in extraEnv { env[k] = v }
		return await Shell.run(Paths.wine, args, cwd: cwd, env: env, log: log)
	}

	/// Waits until every process of the prefix has exited.
	static func waitForServer(log: String) async {
		_ = await Shell.run(Paths.wineserver, ["-w"], env: baseEnvironment(), log: log)
	}

	static func killServer() {
		try? Shell.spawn(Paths.wineserver, ["-k"], cwd: Paths.support, env: baseEnvironment(), log: Paths.logs + "/wineserver.log")
	}

	// MARK: DXVK

	static let dxvkDLLs = ["d3d8", "d3d9", "d3d10core", "d3d11", "dxgi"]
	static var bundledDXVKVersion: String {
		(try? String(contentsOfFile: Paths.dxvk + "/version", encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "unknown"
	}
	static var dxvkStamp: String { Paths.prefix + "/.kepler-dxvk-version" }
	static var dxvkIsCurrent: Bool {
		(try? String(contentsOfFile: dxvkStamp, encoding: .utf8)) == bundledDXVKVersion
	}

	/// Copies the bundled DXVK into the prefix: 64-bit DLLs to system32, 32-bit DLLs to syswow64.
	static func installDXVK() throws {
		let fm = FileManager.default
		let win = Paths.driveC + "/windows"
		for (arch, dir) in [("x64", "system32"), ("x32", "syswow64")] {
			for dll in dxvkDLLs {
				let src = Paths.dxvk + "/\(arch)/\(dll).dll"
				let dst = win + "/\(dir)/\(dll).dll"
				guard fm.fileExists(atPath: src) else { continue }
				try? fm.removeItem(atPath: dst)
				try fm.copyItem(atPath: src, toPath: dst)
			}
		}
		try bundledDXVKVersion.write(toFile: dxvkStamp, atomically: true, encoding: .utf8)
	}

	/// Makes DXVK's DLLs win over Wine's builtin ones for the whole prefix.
	static func setDXVKOverrides(log: String) async {
		for dll in dxvkDLLs {
			_ = await run(["reg", "add", "HKCU\\Software\\Wine\\DllOverrides", "/v", dll, "/d", "native,builtin", "/f"], log: log)
		}
	}

	// MARK: Display and keyboard

	/// What the prefix's Mac driver settings should be, as written to its stamp file.
	static var macDriverWanted: String { "retina=\(Config.retina) commandIsCtrl=\(Config.commandIsCtrl) webhelper=wined3d-gl dpiAware=\(Config.retina)" }
	static var macDriverStamp: String { Paths.prefix + "/.kepler-mac-driver" }
	static var macDriverIsCurrent: Bool { (try? String(contentsOfFile: macDriverStamp, encoding: .utf8)) == macDriverWanted }

	/// Retina mode with 192 DPI (so Steam and other DPI-aware programs are sharp at 200%), ⌘ as Ctrl,
	/// and Steam's web helper on Wine's own D3D11 over OpenGL: Chromium on DXVK flickers while
	/// pages move, on ANGLE-Vulkan the window is black, ANGLE-OpenGL cannot share contexts,
	/// and wined3d's OpenGL renderer was preferred over its Vulkan one in testing.
	/// Wine reads these when a process starts: programs already running keep the old values.
	static func applyMacDriverSettings(log: String) async throws {
		let yn = { (on: Bool) in on ? "y" : "n" }
		let dpi = Config.retina ? "000000c0" : "00000060"
		// Wine scales programs that do not declare DPI awareness, like Windows does: at 192 DPI they
		// would see a 1440×900 screen and be stretched. Declaring every program DPI-aware (Wine reads
		// the Layers key's default value for all programs) gives games the full Retina resolution;
		// old programs that cannot scale themselves draw small instead of blurry.
		let compat = Config.retina ? "@=\"~ HIGHDPIAWARE\"" : "@=-"
		let reg = """
		Windows Registry Editor Version 5.00

		[HKEY_CURRENT_USER\\Software\\Wine\\Mac Driver]
		"RetinaMode"="\(yn(Config.retina))"
		"LeftCommandIsCtrl"="\(yn(Config.commandIsCtrl))"
		"RightCommandIsCtrl"="\(yn(Config.commandIsCtrl))"

		[HKEY_CURRENT_USER\\Software\\Wine\\AppDefaults\\steamwebhelper_real.exe\\DllOverrides]
		"d3d10core"="builtin"
		"d3d11"="builtin"
		"dxgi"="builtin"

		[HKEY_CURRENT_USER\\Software\\Wine\\AppDefaults\\steamwebhelper_real.exe\\Direct3D]
		"renderer"="gl"

		[HKEY_CURRENT_USER\\Software\\Microsoft\\Windows NT\\CurrentVersion\\AppCompatFlags\\Layers]
		\(compat)

		[HKEY_CURRENT_USER\\Control Panel\\Desktop]
		"LogPixels"=dword:\(dpi)

		[HKEY_LOCAL_MACHINE\\System\\CurrentControlSet\\Hardware Profiles\\Current\\Software\\Fonts]
		"LogPixels"=dword:\(dpi)

		"""
		let file = Paths.support + "/mac-driver.reg"
		try reg.write(toFile: file, atomically: true, encoding: .utf8)
		let status = await run(["regedit", "/S", file], log: log)
		guard status == 0 else { throw SetupError("regedit failed (exit status \(status)).") }
		try macDriverWanted.write(toFile: macDriverStamp, atomically: true, encoding: .utf8)
	}

	/// Per program: DPI-aware (full Retina resolution) or not (Wine scales it up from half the
	/// resolution: fewer pixels to draw, so more FPS). Keyed by exe name, like Wine looks it up.
	static func setRetina(forExe exe: String, on: Bool, log: String) async {
		_ = await run(["reg", "add", "HKCU\\Software\\Microsoft\\Windows NT\\CurrentVersion\\AppCompatFlags\\Layers",
					   "/v", exe.lowercased(), "/d", on ? "~ HIGHDPIAWARE" : "~ DPIUNAWARE", "/f"], log: log)
	}

	// MARK: Steam web helper

	/// Steam's web helper is Chromium; under winemac its out-of-process GPU compositor leaves the
	/// Steam window black. The wrapper starts the real helper with in-process GPU flags.
	/// Steam updates replace steamwebhelper.exe, so this runs before every Steam start.
	static func installWebhelperWrapper() {
		let fm = FileManager.default
		let cef = Paths.steamDir + "/bin/cef/cef.win64"
		let helper = cef + "/steamwebhelper.exe"
		let real = cef + "/steamwebhelper_real.exe"
		guard fm.fileExists(atPath: helper), fm.fileExists(atPath: Paths.webhelperWrapper) else { return }
		let size = (try? fm.attributesOfItem(atPath: helper)[.size] as? Int) ?? 0
		// The real helper is ~10 MB, the wrapper well under 1 MB: only ever move a real helper aside.
		if size > 2_000_000 {
			try? fm.removeItem(atPath: real)
			try? fm.moveItem(atPath: helper, toPath: real)
			try? fm.copyItem(atPath: Paths.webhelperWrapper, toPath: helper)
		} else if !fm.contentsEqual(atPath: helper, andPath: Paths.webhelperWrapper) {
			try? fm.removeItem(atPath: helper)
			try? fm.copyItem(atPath: Paths.webhelperWrapper, toPath: helper)
		}
	}

	/// Starts Steam once so its bootstrapper downloads the client, waits until the client is up
	/// (its web helper is running), closes it again and puts the web helper wrapper in place.
	/// Without this the first start fails with "failed to load steamui.dll" under -noverifyfiles,
	/// and the first window would be black because the wrapper can only replace a helper that exists.
	static func bootstrapSteam(log: String) async throws {
		let helper = Paths.steamDir + "/bin/cef/cef.win64/steamwebhelper.exe"
		if Paths.steamClientReady && FileManager.default.fileExists(atPath: helper) {
			installWebhelperWrapper()
			return
		}
		// Case-insensitive: after updating itself Steam restarts as "steam.exe".
		let running = { (pattern: String) in !Shell.output("/usr/bin/pgrep", ["-if", pattern]).isEmpty }
		// No -noverifyfiles: that flag makes the bootstrapper skip the download.
		try Shell.spawn(Paths.wine, ["Steam.exe", "-cef-disable-sandbox", "-no-cef-sandbox"],
						cwd: Paths.steamDir, env: baseEnvironment(), log: log)
		let deadline = Date().addingTimeInterval(30 * 60)
		while !(Paths.steamClientReady && running("steamwebhelper")) {
			if Date() > deadline {
				killServer()
				throw SetupError("Steam did not finish downloading its client in 30 minutes. Steam's own log is in the prefix at Program Files (x86)/Steam/logs/bootstrap_log.txt.")
			}
			try await Task.sleep(nanoseconds: 3_000_000_000)
		}
		// Let the client settle, then ask it to quit; force it if it does not within a minute.
		try await Task.sleep(nanoseconds: 10_000_000_000)
		_ = await run(["Steam.exe", "-shutdown"], cwd: Paths.steamDir, log: log)
		for _ in 0..<30 where running("Steam\\.exe") || running("steamwebhelper") {
			try await Task.sleep(nanoseconds: 2_000_000_000)
		}
		killServer()
		await waitForServer(log: log)
		// A Steam that was restarting while the server went down is left without a server and spins;
		// nothing of this prefix should be running at this point.
		_ = Shell.output("/usr/bin/pkill", ["-9", "-if", "\\\\Steam\\\\(steam\\.exe|bin\\\\cef)|steamservice\\.exe"])
		installWebhelperWrapper()
		guard let size = try? FileManager.default.attributesOfItem(atPath: helper)[.size] as? Int, size < 2_000_000 else {
			throw SetupError("Steam's client was downloaded, but its web helper could not be replaced.")
		}
	}

	// MARK: NVAPI stub

	/// Some 32-bit games (e.g. GTA IV) hang when nvapi.dll is missing; the stub answers "no NVIDIA GPU".
	static func installNvapiStub() throws {
		let dst = Paths.driveC + "/windows/syswow64/nvapi.dll"
		try? FileManager.default.removeItem(atPath: dst)
		try FileManager.default.copyItem(atPath: Paths.nvapiStub, toPath: dst)
	}

	// MARK: Idle-Wine reaper

	static let reaperLabel = "io.github.wowodymyr.keplergames.wine-reaper"
	static var reaperPlist: String { Paths.home + "/Library/LaunchAgents/\(reaperLabel).plist" }
	static var reaperInstalled: Bool { FileManager.default.fileExists(atPath: reaperPlist) }

	/// A LaunchAgent that stops Wine every time only Wine's own background processes are left.
	static func installReaper() throws {
		let plist: [String: Any] = [
			"Label": reaperLabel,
			"ProgramArguments": ["/bin/bash", Paths.reaperScript, Paths.wineBin, Paths.prefix, Paths.logs],
			"StartInterval": 10,
			"RunAtLoad": true,
			"StandardOutPath": "/dev/null",
			"StandardErrorPath": "/dev/null",
		]
		try FileManager.default.createDirectory(atPath: Paths.home + "/Library/LaunchAgents", withIntermediateDirectories: true)
		let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
		uninstallReaper()
		try data.write(to: URL(fileURLWithPath: reaperPlist))
		_ = Shell.output("/bin/launchctl", ["bootstrap", "gui/\(getuid())", reaperPlist])
	}

	static func uninstallReaper() {
		guard reaperInstalled else { return }
		_ = Shell.output("/bin/launchctl", ["bootout", "gui/\(getuid())/\(reaperLabel)"])
		try? FileManager.default.removeItem(atPath: reaperPlist)
	}
}
