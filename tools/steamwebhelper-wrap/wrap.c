// steamwebhelper.exe wrapper for Wine on macOS.
// Steam launches this file; it starts steamwebhelper_real.exe from the same folder
// with the original arguments plus extra Chromium flags, then returns its exit code.
// Chromium's child processes are started from steamwebhelper_real.exe directly.
// Why: winemac cannot show a child window owned by another process, so the
// out-of-process GPU/compositor leaves the Steam window black. --in-process-gpu
// keeps the compositor inside the browser process, which then draws on the GPU
// (through Wine's own D3D11, set per program by Kepler Games; DXVK flickers here).
// --disable-stack-profiler: Chromium's sampling profiler copies other threads'
// stacks and faults on Wine's stack layout (crash in libcef, winedbg pops up).
// No job object: Chromium under a Wine job object relaunches itself in a loop.
// Instead it watches the Steam client and ends the real helper when Steam exits;
// Kepler Games also removes any orphans before starting Steam.
// Extra flags can be overridden with the STEAM_WEBHELPER_FLAGS environment variable.
#include <windows.h>
#include <wchar.h>

static const wchar_t *k_default_flags = L"--in-process-gpu --disable-stack-profiler";

int WINAPI wWinMain(HINSTANCE inst, HINSTANCE prev, LPWSTR unused, int show) {
	(void)inst; (void)prev; (void)unused; (void)show;

	wchar_t self[MAX_PATH];
	DWORD n = GetModuleFileNameW(NULL, self, MAX_PATH);
	if (n == 0 || n >= MAX_PATH) return 1;
	wchar_t *slash = wcsrchr(self, L'\\');
	if (!slash) return 1;
	slash[1] = 0;

	wchar_t real[MAX_PATH + 32];
	wcscpy(real, self);
	wcscat(real, L"steamwebhelper_real.exe");

	// Skip argv[0] in the original command line.
	const wchar_t *cl = GetCommandLineW();
	if (*cl == L'"') { cl++; while (*cl && *cl != L'"') cl++; if (*cl) cl++; }
	else { while (*cl && *cl != L' ' && *cl != L'\t') cl++; }
	while (*cl == L' ' || *cl == L'\t') cl++;

	wchar_t envflags[1024];
	const wchar_t *flags = k_default_flags;
	DWORD e = GetEnvironmentVariableW(L"STEAM_WEBHELPER_FLAGS", envflags, 1024);
	if (e > 0 && e < 1024) flags = envflags;

	size_t len = wcslen(real) + wcslen(cl) + wcslen(flags) + 8;
	wchar_t *cmd = (wchar_t *)HeapAlloc(GetProcessHeap(), 0, len * sizeof(wchar_t));
	if (!cmd) return 1;
	wcscpy(cmd, L"\""); wcscat(cmd, real); wcscat(cmd, L"\" ");
	wcscat(cmd, cl); wcscat(cmd, L" "); wcscat(cmd, flags);

	STARTUPINFOW si; PROCESS_INFORMATION pi;
	ZeroMemory(&si, sizeof(si)); si.cb = sizeof(si);
	ZeroMemory(&pi, sizeof(pi));
	if (!CreateProcessW(real, cmd, NULL, NULL, TRUE, 0, NULL, NULL, &si, &pi)) return 1;
	// Watch the Steam client (pid passed as -steampid=N): if it exits first, end the real
	// web helper too, so no orphaned browser keeps running after Steam is closed.
	HANDLE steam = NULL;
	const wchar_t *sp = wcsstr(cl, L"-steampid=");
	if (sp) {
		DWORD steampid = (DWORD)wcstoul(sp + 10, NULL, 10);
		if (steampid) steam = OpenProcess(SYNCHRONIZE, FALSE, steampid);
	}
	if (steam) {
		HANDLE hs[2] = { pi.hProcess, steam };
		if (WaitForMultipleObjects(2, hs, FALSE, INFINITE) == WAIT_OBJECT_0 + 1) {
			Sleep(5000); // give it a moment to quit by itself
			if (WaitForSingleObject(pi.hProcess, 0) == WAIT_TIMEOUT) TerminateProcess(pi.hProcess, 0);
		}
		CloseHandle(steam);
	}
	WaitForSingleObject(pi.hProcess, INFINITE);
	DWORD code = 0;
	GetExitCodeProcess(pi.hProcess, &code);
	CloseHandle(pi.hThread); CloseHandle(pi.hProcess);
	return (int)code;
}
