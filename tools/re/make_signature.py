"""Make a byte pattern ("signature") that finds a function in CrabChampions-Win64-Shipping.exe.

    python tools/re/make_signature.py 0x140d11870 [0x140c989f0 ...]

For each function address it disassembles the start of the function, replaces every byte that is likely to
change when the game is rebuilt (relative call/jump targets, RIP-relative addresses of globals) with "??",
and keeps adding instructions until the pattern matches exactly one place in the executable's code section.
The printed pattern is what the native mod searches for at startup, so a game update that moves the
function does not break it (unless the function itself changes).

Needs: pip install pefile capstone
"""
import os, re, sys
import pefile
from capstone import Cs, CS_ARCH_X86, CS_MODE_64
from capstone.x86 import X86_OP_MEM, X86_OP_IMM, X86_REG_RIP

# The game's executable: in CRAB_WIN64 (the game's Binaries/Win64 folder, as the other tools use) or Steam's
# standard install path.
EXE = os.path.join(os.environ.get("CRAB_WIN64") or r"C:/Program Files (x86)/Steam/steamapps/common/Crab Champions/CrabChampions/Binaries/Win64",
                   "CrabChampions-Win64-Shipping.exe")
MAX_INSNS = 40


def load_text(path):
    pe = pefile.PE(path, fast_load=True)
    base = pe.OPTIONAL_HEADER.ImageBase
    for s in pe.sections:
        if s.Name.rstrip(b"\0") == b".text":
            return base, base + s.VirtualAddress, s.get_data()
    raise SystemExit(".text not found")


def masked(insn):
    """Bytes of one instruction, with unstable parts as None."""
    b = list(insn.bytes)
    off = insn.disp_offset if insn.disp_offset else 0
    for op in insn.operands:
        if op.type == X86_OP_MEM and op.mem.base == X86_REG_RIP and off:
            for i in range(off, off + insn.disp_size):
                b[i] = None
    # relative call / jmp with 32-bit displacement (E8 / E9 / 0F 8x)
    if insn.mnemonic in ("call", "jmp") or insn.mnemonic.startswith("j"):
        if insn.imm_size == 4 and any(op.type == X86_OP_IMM for op in insn.operands):
            for i in range(insn.imm_offset, insn.imm_offset + 4):
                b[i] = None
    return b


def to_regex(pattern):
    return re.compile(b"".join(b"." if x is None else re.escape(bytes([x])) for x in pattern), re.DOTALL)


def signature(text_va, text, va):
    md = Cs(CS_ARCH_X86, CS_MODE_64)
    md.detail = True
    start = va - text_va
    pattern = []
    for n, insn in enumerate(md.disasm(text[start:start + 400], va)):
        if n >= MAX_INSNS:
            break
        pattern += masked(insn)
        if sum(x is not None for x in pattern) < 8:
            continue
        hits = [m.start() for m in to_regex(pattern).finditer(text)]
        if hits == [start]:
            return pattern
    return None


def fmt(pattern):
    return " ".join("??" if x is None else f"{x:02X}" for x in pattern)


if __name__ == "__main__":
    base, text_va, text = load_text(EXE)
    for arg in sys.argv[1:]:
        va = int(arg, 16)
        p = signature(text_va, text, va)
        print(f"{va:#x} (rva {va - base:#x}): " + (fmt(p) if p else "no unique pattern found"))
