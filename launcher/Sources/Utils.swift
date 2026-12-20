// Process list, process spawning and icon extraction helpers.

import AppKit

/// Reads every process's argv[0] in-process (sysctl KERN_PROCARGS2), instead of spawning ps.
/// Wine processes show their Windows path (C:\\...\\Game.exe) there.
enum ProcessList {
	static func commandLines() -> String {
		var size = 0
		var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0]
		guard sysctl(&mib, 4, nil, &size, nil, 0) == 0, size > 0 else { return "" }
		let count = size / MemoryLayout<kinfo_proc>.stride
		var procs = [kinfo_proc](repeating: kinfo_proc(), count: count + 16)
		size = procs.count * MemoryLayout<kinfo_proc>.stride
		guard sysctl(&mib, 4, &procs, &size, nil, 0) == 0 else { return "" }
		let n = size / MemoryLayout<kinfo_proc>.stride
		var out = ""
		var buf = [CChar](repeating: 0, count: 4096)
		for i in 0..<n {
			let pid = procs[i].kp_proc.p_pid
			if pid <= 0 { continue }
			var amib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
			var len = buf.count
			guard sysctl(&amib, 3, &buf, &len, nil, 0) == 0, len > MemoryLayout<Int32>.size else { continue }
			// Layout: argc (int32), exec path, NULs, argv[0], ...
			var j = MemoryLayout<Int32>.size
			while j < len && buf[j] != 0 { j += 1 }
			while j < len && buf[j] == 0 { j += 1 }
			var k = j
			while k < len && buf[k] != 0 { k += 1 }
			if k > j {
				out += String(decoding: buf[j..<k].map { UInt8(bitPattern: $0) }, as: UTF8.self)
				out += "\n"
			}
		}
		return out
	}
}

enum Shell {
	static func output(_ exe: String, _ args: [String]) -> String {
		let p = Process()
		p.executableURL = URL(fileURLWithPath: exe)
		p.arguments = args
		let pipe = Pipe()
		p.standardOutput = pipe
		p.standardError = FileHandle.nullDevice
		do { try p.run() } catch { return "" }
		let data = pipe.fileHandleForReading.readDataToEndOfFile()
		p.waitUntilExit()
		return String(data: data, encoding: .utf8) ?? ""
	}

	static func spawn(_ exe: String, _ args: [String], cwd: String, env: [String: String], log: String) throws {
		let p = Process()
		p.executableURL = URL(fileURLWithPath: exe)
		p.arguments = args
		p.currentDirectoryURL = URL(fileURLWithPath: cwd)
		p.environment = env
		FileManager.default.createFile(atPath: log, contents: nil)
		let fh = FileHandle(forWritingAtPath: log)
		p.standardOutput = fh ?? FileHandle.nullDevice
		p.standardError = fh ?? FileHandle.nullDevice
		p.standardInput = FileHandle.nullDevice
		try p.run()
	}

	/// Runs a program to completion, appending its output to a log. Returns the exit status.
	static func run(_ exe: String, _ args: [String], cwd: String? = nil, env: [String: String], log: String) async -> Int32 {
		await withCheckedContinuation { cont in
			let p = Process()
			p.executableURL = URL(fileURLWithPath: exe)
			p.arguments = args
			if let cwd { p.currentDirectoryURL = URL(fileURLWithPath: cwd) }
			p.environment = env
			if !FileManager.default.fileExists(atPath: log) { FileManager.default.createFile(atPath: log, contents: nil) }
			let fh = FileHandle(forWritingAtPath: log)
			fh?.seekToEndOfFile()
			p.standardOutput = fh ?? FileHandle.nullDevice
			p.standardError = fh ?? FileHandle.nullDevice
			p.standardInput = FileHandle.nullDevice
			p.terminationHandler = { cont.resume(returning: $0.terminationStatus) }
			do { try p.run() } catch { cont.resume(returning: -1) }
		}
	}

	/// Splits a command line into arguments, honouring double quotes.
	static func splitArgs(_ s: String) -> [String] {
		var out: [String] = [], cur = "", inQuote = false, has = false
		for ch in s {
			if ch == "\"" { inQuote.toggle(); has = true; continue }
			if ch == " " && !inQuote { if has { out.append(cur); cur = ""; has = false }; continue }
			cur.append(ch); has = true
		}
		if has { out.append(cur) }
		return out
	}

	static func joinArgs(_ a: [String]) -> String {
		a.map { $0.contains(" ") || $0.isEmpty ? "\"\($0)\"" : $0 }.joined(separator: " ")
	}
}

// MARK: - Icon extraction from Windows executables

enum PEIcon {
	static func extract(from path: String) -> NSImage? {
		guard let data = FileManager.default.contents(atPath: path) else { return nil }
		let b = [UInt8](data)
		func u16(_ o: Int) -> Int? { o >= 0 && o + 2 <= b.count ? Int(b[o]) | Int(b[o + 1]) << 8 : nil }
		func u32(_ o: Int) -> Int? {
			o >= 0 && o + 4 <= b.count ? Int(b[o]) | Int(b[o + 1]) << 8 | Int(b[o + 2]) << 16 | Int(b[o + 3]) << 24 : nil
		}
		guard let pe = u32(0x3C), u32(pe) == 0x4550, let nSect = u16(pe + 6), let optSize = u16(pe + 20) else { return nil }
		let opt = pe + 24
		guard let magic = u16(opt) else { return nil }
		let dirs = opt + (magic == 0x20B ? 112 : 96)
		guard let resRVA = u32(dirs + 2 * 8), resRVA != 0 else { return nil }
		let sects = opt + optSize
		func rvaToOff(_ rva: Int) -> Int? {
			for i in 0..<nSect {
				let s = sects + i * 40
				guard let vsz = u32(s + 8), let va = u32(s + 12), let rsz = u32(s + 16), let raw = u32(s + 20) else { return nil }
				if rva >= va && rva < va + max(vsz, rsz) { return rva - va + raw }
			}
			return nil
		}
		guard let base = rvaToOff(resRVA) else { return nil }
		// Returns (id or -1 for named, target offset, isDirectory) for the entries of a resource directory.
		func entries(_ off: Int) -> [(id: Int, target: Int, isDir: Bool)] {
			guard let named = u16(base + off + 12), let ids = u16(base + off + 14) else { return [] }
			var out: [(Int, Int, Bool)] = []
			for i in 0..<(named + ids) {
				let e = base + off + 16 + i * 8
				guard let name = u32(e), let target = u32(e + 4) else { break }
				let id = (name & 0x8000_0000) != 0 ? -1 : name
				out.append((id, target & 0x7FFF_FFFF, (target & 0x8000_0000) != 0))
			}
			return out
		}
		// Follows a type/name/language path down to the bytes of the first matching leaf.
		func leaf(type: Int, name: Int?) -> [UInt8]? {
			guard let t = entries(0).first(where: { $0.id == type && $0.isDir }) else { return nil }
			let names = entries(t.target)
			guard let n = (name == nil ? names.first : names.first(where: { $0.id == name! })), n.isDir,
				  let lang = entries(n.target).first, !lang.isDir,
				  let rva = u32(base + lang.target), let size = u32(base + lang.target + 4),
				  let off = rvaToOff(rva), off + size <= b.count else { return nil }
			return Array(b[off..<off + size])
		}
		guard let group = leaf(type: 14, name: nil), group.count >= 6 else { return nil }
		let count = Int(group[4]) | Int(group[5]) << 8
		var best: (score: Int, entry: ArraySlice<UInt8>, id: Int)? = nil
		for i in 0..<count {
			let o = 6 + i * 14
			guard o + 14 <= group.count else { break }
			let w = group[o] == 0 ? 256 : Int(group[o])
			let bits = Int(group[o + 6]) | Int(group[o + 7]) << 8
			let id = Int(group[o + 12]) | Int(group[o + 13]) << 8
			let score = w * 100 + bits
			if best == nil || score > best!.score { best = (score, group[o..<o + 12], id) }
		}
		guard let pick = best, let img = leaf(type: 3, name: pick.id) else { return nil }
		// A one-image .ico: header, one directory entry, then the image.
		var ico: [UInt8] = [0, 0, 1, 0, 1, 0]
		ico += Array(pick.entry.prefix(8))
		let size = UInt32(img.count), offset = UInt32(6 + 16)
		ico += withUnsafeBytes(of: size.littleEndian, Array.init)
		ico += withUnsafeBytes(of: offset.littleEndian, Array.init)
		ico += img
		return NSImage(data: Data(ico))
	}
}
