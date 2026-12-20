"""Patch the running game in memory so enemies can damage enemies (throwaway test, nothing on disk changes).

CanDamage (0x140d11870 at the default image base) ends with
    140d118ed: cmp qword ptr [rbx + 0x240], 0   ; target has no player state?
    140d118f5: je  0x140d118ad                  ; -> return false (enemy hitting enemy)
We replace the 2-byte `je` (74 B6) with two NOPs, so that case returns true.
Usage: python patch_candamage.py [--undo]
"""
import ctypes, ctypes.wintypes as wt, sys, subprocess

RVA = 0x140d118f5 - 0x140000000
ORIG, NEW = bytes([0x74, 0xB6]), bytes([0x90, 0x90])
EXE = "CrabChampions-Win64-Shipping.exe"

k32, psapi = ctypes.WinDLL("kernel32", use_last_error=True), ctypes.WinDLL("psapi", use_last_error=True)
k32.OpenProcess.restype = wt.HANDLE
k32.ReadProcessMemory.argtypes = [wt.HANDLE, ctypes.c_void_p, ctypes.c_void_p, ctypes.c_size_t, ctypes.POINTER(ctypes.c_size_t)]
k32.WriteProcessMemory.argtypes = k32.ReadProcessMemory.argtypes
k32.VirtualProtectEx.argtypes = [wt.HANDLE, ctypes.c_void_p, ctypes.c_size_t, wt.DWORD, ctypes.POINTER(wt.DWORD)]
psapi.EnumProcessModulesEx.argtypes = [wt.HANDLE, ctypes.POINTER(ctypes.c_void_p), wt.DWORD, ctypes.POINTER(wt.DWORD), wt.DWORD]
psapi.GetModuleBaseNameW.argtypes = [wt.HANDLE, ctypes.c_void_p, wt.LPWSTR, wt.DWORD]

out = subprocess.run(["tasklist", "/FI", f"IMAGENAME eq {EXE}", "/FO", "CSV", "/NH"], capture_output=True, text=True).stdout
pids = [int(l.split('","')[1]) for l in out.strip().splitlines() if EXE in l]
if len(pids) != 1: sys.exit(f"expected one game process, found {pids}")
h = k32.OpenProcess(0x0438, False, pids[0])  # VM_OPERATION | VM_READ | VM_WRITE | QUERY_INFORMATION
if not h: sys.exit(f"OpenProcess failed {ctypes.get_last_error()}")
mods, need = (ctypes.c_void_p * 1024)(), wt.DWORD()
psapi.EnumProcessModulesEx(h, mods, ctypes.sizeof(mods), ctypes.byref(need), 3)
base = None
for m in mods[: need.value // ctypes.sizeof(ctypes.c_void_p)]:
    name = ctypes.create_unicode_buffer(260); psapi.GetModuleBaseNameW(h, m, name, 260)
    if name.value.lower() == EXE.lower(): base = m; break
if not base: sys.exit("game module not found")
addr = base + RVA
undo = "--undo" in sys.argv
want, put = (NEW, ORIG) if undo else (ORIG, NEW)
buf, n = ctypes.create_string_buffer(2), ctypes.c_size_t()
k32.ReadProcessMemory(h, addr, buf, 2, ctypes.byref(n))
if buf.raw == put: print(f"already {'original' if undo else 'patched'} at {addr:#x}"); sys.exit(0)
if buf.raw != want: sys.exit(f"unexpected bytes {buf.raw.hex()} at {addr:#x}; not touching it")
old = wt.DWORD()
k32.VirtualProtectEx(h, addr, 2, 0x40, ctypes.byref(old))
ok = k32.WriteProcessMemory(h, addr, put, 2, ctypes.byref(n))
k32.VirtualProtectEx(h, addr, 2, old.value, ctypes.byref(old))
k32.FlushInstructionCache(h, ctypes.c_void_p(addr), 2)
print(f"{'restored' if undo else 'patched'} {addr:#x} (base {base:#x}): ok={bool(ok)}")
