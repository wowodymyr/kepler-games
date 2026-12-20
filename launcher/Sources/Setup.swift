// First-run setup assistant: where the Wine prefix lives, what goes into it.

import SwiftUI
import AppKit
import Metal

@MainActor
final class SetupModel: ObservableObject {
	enum Step: Int { case welcome, prefix, options, install, done }
	enum PrefixMode { case create, existing }
	enum TaskState { case pending, running, done, failed, skipped }

	struct SetupTask: Identifiable {
		let id: String
		let title: String
		var state: TaskState = .pending
	}

	@Published var showing = false
	@Published var step = Step.welcome
	@Published var mode = PrefixMode.create
	@Published var newPath = Paths.defaultPrefix
	@Published var existingPath = ""
	@Published var installSteam = true
	@Published var installNvapi = false
	@Published var autoStop = true
	@Published var tasks: [SetupTask] = []
	@Published var error: String? = nil
	@Published var running = false

	let log = Paths.logs + "/setup.log"
	let steamSetupURL = URL(string: "https://cdn.cloudflare.steamstatic.com/client/installer/SteamSetup.exe")!

	func start() {
		step = .welcome
		error = nil
		tasks = []
		if let p = Config.prefixPath, Paths.isPrefix(p) {
			mode = .existing
			existingPath = p
		}
		autoStop = Config.prefixPath == nil ? true : Wine.reaperInstalled
		showing = true
	}

	func cancel() {
		guard !running else { return }
		showing = !Config.isSetUp
		if showing { step = .welcome }
	}

	var chosenPath: String { mode == .create ? newPath : existingPath }

	/// Why the chosen prefix location cannot be used, or nil if it can.
	var prefixProblem: String? {
		let fm = FileManager.default
		let path = chosenPath
		if path.isEmpty { return "Choose a folder." }
		switch mode {
		case .create:
			if Paths.isPrefix(path) { return "There is already a Wine prefix here. Choose “Use an existing prefix” to keep it." }
			if let items = try? fm.contentsOfDirectory(atPath: path), !items.filter({ !$0.hasPrefix(".") }).isEmpty {
				return "This folder is not empty. Choose an empty or new folder."
			}
		case .existing:
			if !Paths.isPrefix(path) { return "This folder is not a Wine prefix (no drive_c and system.reg)." }
		}
		return nil
	}

	var steamClientReady: Bool { FileManager.default.fileExists(atPath: chosenPath + "/drive_c/Program Files (x86)/Steam/steamui.dll") }
	var steamInstalled: Bool { FileManager.default.fileExists(atPath: chosenPath + "/drive_c/Program Files (x86)/Steam/Steam.exe") }

	// MARK: Installation

	func install(store: Store) {
		step = .install
		error = nil
		running = true
		let creating = mode == .create
		tasks = [SetupTask(id: "prefix", title: creating ? "Create the Wine prefix" : "Update the Wine prefix"),
				 SetupTask(id: "dxvk", title: "Install DXVK \(Wine.bundledDXVKVersion)"),
				 SetupTask(id: "display", title: "Set up Retina display and keyboard")]
		if installSteam && !steamInstalled {
			tasks.append(SetupTask(id: "steam-dl", title: "Download Steam"))
			tasks.append(SetupTask(id: "steam", title: "Install Steam"))
		}
		if (installSteam && !steamInstalled) || (steamInstalled && !steamClientReady) {
			tasks.append(SetupTask(id: "steam-update", title: "Download the Steam client (about 250 MB)"))
		}
		if installNvapi { tasks.append(SetupTask(id: "nvapi", title: "Install the NVAPI stub")) }
		tasks.append(SetupTask(id: "reaper", title: autoStop ? "Stop idle Wine automatically" : "Leave idle Wine running"))

		// Switch the app to the chosen prefix; it only counts as set up once everything succeeds.
		Wine.killServer()
		Config.isSetUp = false
		Config.prefixPath = chosenPath
		try? FileManager.default.createDirectory(atPath: Paths.logs, withIntermediateDirectories: true)
		try? "Kepler Games setup, \(Date())\nprefix: \(chosenPath)\n".write(toFile: log, atomically: true, encoding: .utf8)

		Task {
			do {
				try await run("prefix") {
					try FileManager.default.createDirectory(atPath: Paths.prefix, withIntermediateDirectories: true)
					// -i creates a new prefix, -u brings an existing one up to this Wine version.
					let status = await Wine.run(["wineboot", creating ? "-i" : "-u"], log: self.log)
					await Wine.waitForServer(log: self.log)
					guard status == 0, Paths.isPrefix(Paths.prefix) else { throw SetupError("wineboot failed (exit status \(status)).") }
				}
				try await run("dxvk") {
					try Wine.installDXVK()
					await Wine.setDXVKOverrides(log: self.log)
					await Wine.waitForServer(log: self.log)
				}
				try await run("display") {
					try await Wine.applyMacDriverSettings(log: self.log)
					await Wine.waitForServer(log: self.log)
				}
				let installer = Paths.support + "/SteamSetup.exe"
				try await run("steam-dl") {
					let (tmp, response) = try await URLSession.shared.download(from: self.steamSetupURL)
					guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw SetupError("Steam's server answered with an error.") }
					try? FileManager.default.removeItem(atPath: installer)
					try FileManager.default.moveItem(at: tmp, to: URL(fileURLWithPath: installer))
				}
				try await run("steam") {
					// No waitForServer here: if the installer starts Steam, Wine would never go idle.
					let status = await Wine.run([installer, "/S"], log: self.log)
					try? FileManager.default.removeItem(atPath: installer)
					guard FileManager.default.fileExists(atPath: Paths.steamExe) else {
						throw SetupError("The Steam installer finished (exit status \(status)), but Steam.exe is missing.")
					}
				}
				try await run("steam-update") { try await Wine.bootstrapSteam(log: self.log) }
				try await run("nvapi") { try Wine.installNvapiStub() }
				try await run("reaper") {
					if self.autoStop { try Wine.installReaper() } else { Wine.uninstallReaper() }
				}
				Config.isSetUp = true
				store.prefixChanged()
				step = .done
			} catch {
				self.error = error.localizedDescription
			}
			running = false
		}
	}

	/// Runs one task if it is in the list, updating its state.
	private func run(_ id: String, _ body: () async throws -> Void) async throws {
		guard let i = tasks.firstIndex(where: { $0.id == id }) else { return }
		tasks[i].state = .running
		do {
			try await body()
			tasks[i].state = .done
		} catch {
			tasks[i].state = .failed
			appendLog("\(tasks[i].title) failed: \(error.localizedDescription)")
			throw error
		}
	}

	private func appendLog(_ line: String) {
		if let fh = FileHandle(forWritingAtPath: log) {
			fh.seekToEndOfFile()
			fh.write(Data((line + "\n").utf8))
			try? fh.close()
		}
	}
}

struct SetupError: LocalizedError {
	let message: String
	init(_ message: String) { self.message = message }
	var errorDescription: String? { message }
}

// MARK: - Views

struct SetupView: View {
	@EnvironmentObject var model: SetupModel
	@EnvironmentObject var store: Store

	var body: some View {
		VStack(spacing: 0) {
			HStack(spacing: 14) {
				Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56)
				VStack(alignment: .leading, spacing: 2) {
					Text("Kepler Games Setup").font(.title2).bold()
					Text(subtitle).foregroundStyle(.secondary)
				}
				Spacer()
			}
			.padding(.horizontal, 28).padding(.top, 24).padding(.bottom, 16)
			Divider()
			ScrollView {
				Group {
					switch model.step {
					case .welcome: WelcomeStep()
					case .prefix: PrefixStep()
					case .options: OptionsStep()
					case .install: InstallStep()
					case .done: DoneStep()
					}
				}
				.frame(maxWidth: .infinity, alignment: .leading)
				.padding(28)
			}
			Divider()
			buttons.padding(.horizontal, 28).padding(.vertical, 14)
		}
	}

	private var subtitle: String {
		switch model.step {
		case .welcome: return "Welcome"
		case .prefix: return "Step 1 of 3: Wine prefix"
		case .options: return "Step 2 of 3: Components"
		case .install: return "Step 3 of 3: Installing"
		case .done: return "All done"
		}
	}

	@ViewBuilder private var buttons: some View {
		HStack {
			if Config.isSetUp && model.step != .done {
				Button("Cancel") { model.cancel() }.disabled(model.running)
			}
			Spacer()
			switch model.step {
			case .welcome:
				Button("Continue") { model.step = .prefix }.keyboardShortcut(.defaultAction)
			case .prefix:
				Button("Back") { model.step = .welcome }
				Button("Continue") { model.step = .options }
					.keyboardShortcut(.defaultAction).disabled(model.prefixProblem != nil)
			case .options:
				Button("Back") { model.step = .prefix }
				Button("Install") { model.install(store: store) }.keyboardShortcut(.defaultAction)
			case .install:
				if model.error != nil {
					Button("Open Log") { NSWorkspace.shared.open(URL(fileURLWithPath: model.log)) }
					Button("Back") { model.step = .options }
					Button("Try Again") { model.install(store: store) }.keyboardShortcut(.defaultAction)
				} else {
					ProgressView().controlSize(.small)
				}
			case .done:
				if FileManager.default.fileExists(atPath: Paths.steamExe) {
					Button("Open Steam") {
						model.showing = false
						if let steam = store.steamClient { store.launch(steam) }
					}
				}
				Button("Done") { model.showing = false }.keyboardShortcut(.defaultAction)
			}
		}
	}
}

private struct WelcomeStep: View {
	private let gpus = MTLCopyAllDevices().map(\.name)
	private var hasKepler: Bool {
		gpus.contains { name in
			["GT 6", "GT 7", "GTX 6", "GTX 7", "K5000", "K4000"].contains { name.contains($0) }
		}
	}

	var body: some View {
		VStack(alignment: .leading, spacing: 16) {
			Text("Kepler Games runs Windows games on this Mac through Wine, DXVK and a MoltenVK build patched for NVIDIA Kepler graphics on macOS installed with OpenCore Legacy Patcher.")
				.fixedSize(horizontal: false, vertical: true)
			Text("The assistant creates a Wine prefix (a folder that holds the Windows programs), installs DXVK into it and, if you want, Steam.")
				.fixedSize(horizontal: false, vertical: true)
			GroupBox {
				VStack(alignment: .leading, spacing: 6) {
					LabeledRow(label: "macOS", value: ProcessInfo.processInfo.operatingSystemVersionString)
					LabeledRow(label: "Graphics", value: gpus.isEmpty ? "No Metal device found" : gpus.joined(separator: ", "))
				}
				.frame(maxWidth: .infinity, alignment: .leading)
				.padding(4)
			}
			if !hasKepler {
				Label("No NVIDIA Kepler GPU was found. Kepler Games still works with other GPUs, but its fixes target Kepler.", systemImage: "info.circle")
					.foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
			}
		}
	}
}

private struct LabeledRow: View {
	let label: String
	let value: String
	var body: some View {
		HStack(alignment: .firstTextBaseline) {
			Text(label).foregroundStyle(.secondary).frame(width: 80, alignment: .leading)
			Text(value).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
		}
	}
}

private struct PrefixStep: View {
	@EnvironmentObject var model: SetupModel

	var body: some View {
		VStack(alignment: .leading, spacing: 18) {
			Text("Games and their settings are kept in a Wine prefix. A new prefix needs about 2 GB, plus the space for your games.")
				.fixedSize(horizontal: false, vertical: true)
			Picker("", selection: $model.mode) {
				Text("Create a new prefix").tag(SetupModel.PrefixMode.create)
				Text("Use an existing prefix").tag(SetupModel.PrefixMode.existing)
			}
			.pickerStyle(.radioGroup)
			.labelsHidden()
			HStack {
				Text(model.chosenPath.isEmpty ? "No folder chosen" : model.chosenPath)
					.lineLimit(2).truncationMode(.middle)
					.frame(maxWidth: .infinity, alignment: .leading)
					.padding(8)
					.background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.05)))
				Button("Choose…") { choose() }
			}
			if let problem = model.prefixProblem {
				Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
					.fixedSize(horizontal: false, vertical: true)
			} else if model.mode == .existing {
				Text("The prefix is updated for this Wine version. Programs installed in it are kept.")
					.foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
			}
		}
	}

	private func choose() {
		let panel = NSOpenPanel()
		panel.canChooseDirectories = true
		panel.canChooseFiles = false
		panel.canCreateDirectories = true
		panel.message = model.mode == .create ? "Choose an empty folder for the new prefix" : "Choose an existing Wine prefix (the folder with drive_c)"
		let current = model.chosenPath
		panel.directoryURL = URL(fileURLWithPath: current.isEmpty ? Paths.home : (current as NSString).deletingLastPathComponent)
		guard panel.runModal() == .OK, let url = panel.url else { return }
		if model.mode == .create { model.newPath = url.path } else { model.existingPath = url.path }
	}
}

private struct OptionsStep: View {
	@EnvironmentObject var model: SetupModel

	var body: some View {
		VStack(alignment: .leading, spacing: 18) {
			option(isOn: .constant(true), title: "DXVK \(Wine.bundledDXVKVersion)",
				   detail: "Direct3D 8–11 on Vulkan, built for MoltenVK on Kepler. Always installed.")
				.disabled(true)
			if model.steamInstalled {
				option(isOn: .constant(true), title: "Steam",
					   detail: "Already installed in this prefix. Its web helper is patched every time Steam starts.")
					.disabled(true)
			} else {
				option(isOn: $model.installSteam, title: "Steam",
					   detail: "Downloads the Steam installer from Valve. Kepler Games patches Steam's web helper so the Steam window is not black under Wine. The assistant then starts Steam once to download its client (about 250 MB) and closes it again.")
			}
			option(isOn: $model.installNvapi, title: "NVAPI stub",
				   detail: "For 32-bit games that hang without nvapi.dll, such as GTA IV. It reports that there is no NVIDIA GPU.")
			option(isOn: $model.autoStop, title: "Stop idle Wine automatically",
				   detail: "Wine keeps background processes running after a game is closed. A small agent stops them after about 20 seconds.")
		}
	}

	private func option(isOn: Binding<Bool>, title: String, detail: String) -> some View {
		Toggle(isOn: isOn) {
			VStack(alignment: .leading, spacing: 3) {
				Text(title).font(.headline)
				Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
			}
		}
		.toggleStyle(.checkbox)
	}
}

private struct InstallStep: View {
	@EnvironmentObject var model: SetupModel

	var body: some View {
		VStack(alignment: .leading, spacing: 12) {
			ForEach(model.tasks) { t in
				HStack(spacing: 10) {
					icon(t.state).frame(width: 18)
					Text(t.title).foregroundStyle(t.state == .pending ? .secondary : .primary)
				}
			}
			if let error = model.error {
				Label(error, systemImage: "xmark.octagon").foregroundStyle(.red)
					.fixedSize(horizontal: false, vertical: true)
					.padding(.top, 8)
			} else {
				Text("Creating a prefix takes a minute or two.").foregroundStyle(.secondary).padding(.top, 8)
			}
		}
	}

	@ViewBuilder private func icon(_ s: SetupModel.TaskState) -> some View {
		switch s {
		case .pending: Image(systemName: "circle").foregroundStyle(.tertiary)
		case .running: ProgressView().controlSize(.small)
		case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
		case .failed: Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
		case .skipped: Image(systemName: "minus.circle").foregroundStyle(.secondary)
		}
	}
}

private struct DoneStep: View {
	var body: some View {
		VStack(alignment: .leading, spacing: 14) {
			Label("Kepler Games is ready.", systemImage: "checkmark.seal.fill").font(.headline).foregroundStyle(.green)
			if FileManager.default.fileExists(atPath: Paths.steamExe) {
				Text("Open Steam to sign in and install games. Installed Steam games are added with the Import from Steam button in the toolbar.")
					.fixedSize(horizontal: false, vertical: true)
			}
			Text("To add any other Windows program, copy it into the prefix's drive_c folder and use the + button.")
				.fixedSize(horizontal: false, vertical: true)
			Text("Prefix: \(Paths.prefix)").font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
		}
	}
}
