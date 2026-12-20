// Main window, game tiles and the per-game settings sheet.

import SwiftUI
import AppKit
import UniformTypeIdentifiers

@main
struct KeplerGamesApp: App {
	@StateObject private var store = Store()
	@StateObject private var setup = SetupModel()
	var body: some Scene {
		WindowGroup("Kepler Games") {
			Group {
				if setup.showing {
					SetupView().environmentObject(setup).environmentObject(store)
				} else {
					ContentView().environmentObject(store).environmentObject(setup)
				}
			}
			.frame(minWidth: 680, minHeight: 480)
			.onAppear {
				if !Config.isSetUp { setup.start() } else { store.refreshDXVKIfNeeded(); store.refreshMacDriverIfNeeded() }
			}
		}
		.commands {
			CommandGroup(after: .appSettings) {
				Button("Setup Assistant…") { setup.start() }
			}
		}
		Settings {
			AppSettingsView().environmentObject(store).environmentObject(setup)
		}
	}
}

/// Kepler Games ▸ Settings…: the prefix and app-wide options.
struct AppSettingsView: View {
	@EnvironmentObject var store: Store
	@EnvironmentObject var setup: SetupModel
	@State private var reaper = Wine.reaperInstalled
	@State private var retina = Config.retina
	@State private var commandIsCtrl = Config.commandIsCtrl
	@State private var message = ""

	var body: some View {
		Form {
			Section("Wine prefix") {
				Text(Paths.prefix).font(.callout).textSelection(.enabled).lineLimit(2).truncationMode(.middle)
				HStack {
					Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: Paths.prefix)]) }
					Button("Change…") { setup.start() }
				}
			}
			Section {
				Toggle("Retina resolution", isOn: $retina)
					.onChange(of: retina) { on in Config.retina = on; applyDisplay() }
				Toggle("⌘ works as Ctrl (⌘C, ⌘V, ⌘A)", isOn: $commandIsCtrl)
					.onChange(of: commandIsCtrl) { on in Config.commandIsCtrl = on; applyDisplay() }
			} header: {
				Text("Display and keyboard")
			} footer: {
				Text("Retina: Windows programs see the display's full resolution and use 200% scaling, so Steam is sharp and games can pick higher resolutions. Changes apply to programs started after Quit All.")
					.font(.caption).foregroundStyle(.secondary)
			}
			Section("Maintenance") {
				Toggle("Stop Wine automatically when only background processes are left", isOn: $reaper)
					.onChange(of: reaper) { on in
						do { if on { try Wine.installReaper() } else { Wine.uninstallReaper() } }
						catch { message = error.localizedDescription }
					}
				Button("Reinstall DXVK \(Wine.bundledDXVKVersion) into the prefix") {
					do { try Wine.installDXVK(); message = "DXVK reinstalled." } catch { message = error.localizedDescription }
				}
				if !message.isEmpty { Text(message).font(.callout).foregroundStyle(.secondary) }
			}
		}
		.groupedFormStyle()
		.padding(10)
		.frame(width: 520)
	}

	private func applyDisplay() {
		guard Config.isSetUp else { return }
		Task {
			do {
				try await Wine.applyMacDriverSettings(log: Paths.logs + "/settings.log")
				message = store.running.isEmpty && !store.steamRunning ? "Display and keyboard settings saved." : "Saved. Quit All and start the programs again to use them."
			} catch { message = error.localizedDescription }
		}
	}
}

extension View {
	/// The grouped macOS 13 form look, with the plain form as the macOS 12 fallback.
	@ViewBuilder func groupedFormStyle() -> some View {
		if #available(macOS 13.0, *) { self.formStyle(.grouped) } else { self }
	}
}

struct ContentView: View {
	@EnvironmentObject var store: Store
	@State private var editing: Game? = nil
	@State private var confirmStop = false
	private let columns = [GridItem(.adaptive(minimum: 150, maximum: 190), spacing: 18)]

	var body: some View {
		VStack(spacing: 0) {
			ScrollView {
				LazyVGrid(columns: columns, spacing: 18) {
					ForEach(store.games) { g in
						GameTile(game: g, icon: store.icons[g.id], isRunning: store.running.contains(g.id),
								 play: { store.launch(g) }, settings: { editing = g })
							.contextMenu {
								Button("Play") { store.launch(g) }
								Button("Settings…") { editing = g }
								Divider()
								Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: g.exe)]) }
								Button("Open Log") { NSWorkspace.shared.open(URL(fileURLWithPath: g.isSteamClient ? Paths.logs + "/steam.log" : g.logPath)) }
								Divider()
								Button("Remove from List", role: .destructive) { store.remove(g) }
							}
					}
				}
				.padding(20)
			}
			Divider()
			HStack {
				Text(store.status.isEmpty ? "\(store.games.count) games" : store.status)
					.font(.callout).foregroundStyle(.secondary).lineLimit(1)
				Spacer()
				Text(store.running.isEmpty ? "" : "Running: \(store.running.count)")
					.font(.callout).foregroundStyle(.secondary)
			}
			.padding(.horizontal, 14).padding(.vertical, 7)
		}
		.toolbar {
			ToolbarItemGroup {
				Button { addExe() } label: { Label("Add .exe", systemImage: "plus") }
					.help("Add a Windows program from the prefix")
				Button { store.importSteamGames() } label: { Label("Import from Steam", systemImage: "square.and.arrow.down") }
					.help("Add installed Steam games")
				Button { NSWorkspace.shared.open(URL(fileURLWithPath: Paths.logs)) } label: { Label("Logs", systemImage: "doc.text.magnifyingglass") }
					.help("Open the logs folder")
				Button { confirmStop = true } label: { Label("Quit All", systemImage: "stop.circle") }
					.help("Quit all Windows programs, including Steam")
			}
		}
		.sheet(item: $editing) { g in
			GameSettings(game: g) { store.update($0); store.loadIcon($0) }
		}
		.alert("Quit all Windows programs?", isPresented: $confirmStop) {
			Button("Quit All", role: .destructive) { store.stopAllWine() }
			Button("Cancel", role: .cancel) {}
		} message: {
			Text("All games and Steam will be closed. Unsaved progress will be lost.")
		}
	}

	private func addExe() {
		let panel = NSOpenPanel()
		panel.allowedContentTypes = [UTType(filenameExtension: "exe") ?? .data]
		panel.directoryURL = URL(fileURLWithPath: Paths.driveC)
		panel.message = "Choose an .exe inside the Wine prefix (drive_c)"
		if panel.runModal() == .OK, let url = panel.url { store.addExe(url) }
	}
}

struct GameTile: View {
	let game: Game
	let icon: NSImage?
	let isRunning: Bool
	let play: () -> Void
	let settings: () -> Void
	@State private var hover = false

	var body: some View {
		VStack(spacing: 8) {
			ZStack(alignment: .topTrailing) {
				Group {
					if let icon {
						Image(nsImage: icon).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
					} else {
						Image(systemName: "gamecontroller.fill").resizable().aspectRatio(contentMode: .fit)
							.padding(18).foregroundStyle(.secondary)
					}
				}
				.frame(width: 84, height: 84)
				if isRunning {
					Circle().fill(.green).frame(width: 12, height: 12).overlay(Circle().stroke(.background, lineWidth: 2))
				}
			}
			Text(game.name).font(.headline).lineLimit(2).multilineTextAlignment(.center).frame(height: 40, alignment: .top)
			HStack(spacing: 6) {
				Button(action: play) {
					Text(isRunning ? (game.isSteamClient ? "Open" : "Running") : "Play").frame(minWidth: 70)
				}
				.buttonStyle(.borderedProminent)
				.disabled(isRunning && !game.isSteamClient)
				Button(action: settings) { Image(systemName: "slider.horizontal.3") }
					.help("Settings")
			}
		}
		.padding(12)
		.frame(maxWidth: .infinity)
		.background(RoundedRectangle(cornerRadius: 12).fill(hover ? Color.primary.opacity(0.08) : Color.primary.opacity(0.04)))
		.onHover { hover = $0 }
		.onTapGesture(count: 2) { if !isRunning || game.isSteamClient { play() } }
	}
}

struct GameSettings: View {
	@Environment(\.dismiss) private var dismiss
	@State var game: Game
	@State private var argsText = ""
	@State private var envText = ""
	let onSave: (Game) -> Void

	init(game: Game, onSave: @escaping (Game) -> Void) {
		_game = State(initialValue: game)
		_argsText = State(initialValue: Shell.joinArgs(game.args))
		_envText = State(initialValue: game.extraEnv.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " "))
		self.onSave = onSave
	}

	var body: some View {
		VStack(spacing: 0) {
			Text(game.name.isEmpty ? "Untitled" : game.name)
				.font(.title2).bold()
				.lineLimit(1).truncationMode(.tail)
				.frame(maxWidth: .infinity, alignment: .leading)
				.padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 4)
			Form {
				Section {
					TextField("Name", text: $game.name)
					if !game.isSteamClient {
						TextField("Executable", text: $game.exe)
							.lineLimit(1).truncationMode(.head)
							.help(game.exe)
						TextField("Arguments", text: $argsText)
						TextField("Steam AppID", text: Binding(get: { game.steamAppId ?? "" },
															  set: { game.steamAppId = $0.isEmpty ? nil : $0 }))
							.help("If set, Steam is started before the game")
					}
				}
				Section("Overlays") {
					Toggle("DXVK HUD (GPU, Vulkan version, FPS)", isOn: $game.hud)
					Toggle("Shader compilation indicator", isOn: $game.compilerHud)
						.help("Shows pipeline compilation progress (compiler in DXVK_HUD)")
					Toggle("Metal HUD (FPS, frame graph, GPU time, memory)", isOn: $game.metalHud)
				}
				Section("Shaders") {
					Toggle("Async shader compilation", isOn: $game.asyncShaders)
						.help("dxvk.enableAsync and dxvk.gplAsyncCache: compiles new shaders in the background without stutter")
					Toggle("Use all CPU threads for compilation", isOn: $game.fastShaderCompile)
						.help("All CPU threads for DXVK and MVK_CONFIG_SHOULD_MAXIMIZE_CONCURRENT_COMPILATION=1 in MoltenVK (off: 2 DXVK threads)")
				}
				if !game.isSteamClient {
					Section {
						Toggle("Retina resolution", isOn: $game.retina)
							.disabled(!Config.retina)
					} header: {
						Text("Display")
					} footer: {
						Text(Config.retina
							 ? "Off: the game sees half the resolution (1440×900 on a 2880×1800 screen) and macOS scales it up. Four times fewer pixels, so more FPS, but softer. Applies to every game with the same .exe name."
							 : "Retina resolution is off for all programs in Kepler Games → Settings.")
							.font(.caption).foregroundStyle(.secondary)
					}
				}
				Section("Compatibility") {
					Toggle("Vertical sync", isOn: $game.vsync)
					Toggle("Direct3D 11.1 (needed by e.g. Scrap Mechanic)", isOn: $game.fl111)
					TextField("Environment", text: $envText, prompt: Text("NAME=value NAME2=value"))
						.help("Space-separated: NAME=value NAME2=value")
				}
				if game.isSteamClient {
					Section {
						Text("Games started from Steam use Steam's own settings.")
							.font(.callout).foregroundStyle(.secondary)
					}
				}
			}
			.groupedFormStyle()
			.toggleStyle(.switch)
			.controlSize(.small)
			Divider()
			HStack {
				Spacer()
				Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
				Button("Save") {
					game.args = Shell.splitArgs(argsText)
					var env: [String: String] = [:]
					for item in Shell.splitArgs(envText) {
						let parts = item.split(separator: "=", maxSplits: 1).map(String.init)
						if parts.count == 2, !parts[0].isEmpty { env[parts[0]] = parts[1] }
					}
					game.extraEnv = env
					onSave(game)
					dismiss()
				}
				.keyboardShortcut(.defaultAction)
			}
			.padding(.horizontal, 20).padding(.vertical, 14)
		}
		.frame(width: 540, height: game.isSteamClient ? 560 : 680)
	}
}
