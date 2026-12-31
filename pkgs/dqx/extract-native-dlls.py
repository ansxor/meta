#!/usr/bin/env python3
"""Extract embedded native Windows DLLs from an upstream .NET single-file dqxclarity.exe."""
import os
import struct
import sys
import zipfile
import zlib

SIG = bytes.fromhex("8b1202b96a612038727b930214d7a03213f5b9e6efae3318ee3b2dce24b36aae")
WANT = {"LocaleHook.dll", "PacketWarden.dll", "wanakana.dll"}


def extract_managed_dll(exe: bytes) -> bytes:
    sig_pos = exe.rfind(SIG)
    if sig_pos < 8:
        raise RuntimeError(".NET single-file bundle signature not found")
    (pos,) = struct.unpack_from("<q", exe, sig_pos - 8)
    major, _minor, file_count = struct.unpack_from("<III", exe, pos)
    pos += 12

    def rd_str() -> str:
        nonlocal pos
        n = 0
        shift = 0
        while True:
            b = exe[pos]
            pos += 1
            n |= (b & 0x7F) << shift
            if not (b & 0x80):
                break
            shift += 7
        s = exe[pos : pos + n].decode("utf-8")
        pos += n
        return s

    _bundle_id = rd_str()
    if major >= 2:
        pos += 8 * 4 + 8

    for _ in range(file_count):
        off, sz = struct.unpack_from("<qq", exe, pos)
        pos += 16
        csz = 0
        if major >= 6:
            (csz,) = struct.unpack_from("<q", exe, pos)
            pos += 8
        pos += 1  # file type
        rel = rd_str()
        if rel == "dqxclarity.dll":
            raw = exe[off : off + (csz if csz > 0 else sz)]
            return zlib.decompress(raw) if csz > 0 else raw
    raise RuntimeError("dqxclarity.dll not found inside single-file bundle")


def extract_manifest_resources(dll: bytes, out_dir: str) -> set[str]:
    (pe_off,) = struct.unpack_from("<I", dll, 0x3C)
    if dll[pe_off : pe_off + 4] != b"PE\0\0":
        raise RuntimeError("invalid PE header")
    (nsec,) = struct.unpack_from("<H", dll, pe_off + 6)
    (opt_sz,) = struct.unpack_from("<H", dll, pe_off + 20)
    opt_off = pe_off + 24
    (magic,) = struct.unpack_from("<H", dll, opt_off)
    dd_off = opt_off + (112 if magic == 0x20B else 96)
    cli_rva, _cli_sz = struct.unpack_from("<II", dll, dd_off + 14 * 8)

    sec_off = opt_off + opt_sz
    sections = []
    for i in range(nsec):
        s = sec_off + i * 40
        vsz, vrva, rsz, rptr = struct.unpack_from("<IIII", dll, s + 8)
        sections.append((vrva, max(vsz, rsz), rptr))

    def rva2off(rva: int) -> int:
        for vrva, vsz, rptr in sections:
            if vrva <= rva < vrva + vsz:
                return rptr + (rva - vrva)
        raise RuntimeError(f"unmapped RVA {rva:#x}")

    cli_off = rva2off(cli_rva)
    meta_rva, _meta_sz = struct.unpack_from("<II", dll, cli_off + 8)
    res_rva, _res_sz = struct.unpack_from("<II", dll, cli_off + 24)
    res_off = rva2off(res_rva)

    moff = rva2off(meta_rva)
    if dll[moff : moff + 4] != b"BSJB":
        raise RuntimeError("invalid CLI metadata signature")
    (ver_len,) = struct.unpack_from("<I", dll, moff + 12)
    s_hdr = moff + 16 + ver_len + 2
    (n_streams,) = struct.unpack_from("<H", dll, s_hdr)
    s_hdr += 2
    streams = {}
    for _ in range(n_streams):
        so, ss = struct.unpack_from("<II", dll, s_hdr)
        s_hdr += 8
        end = dll.index(b"\0", s_hdr)
        sname = dll[s_hdr:end].decode("ascii")
        s_hdr = (end + 4) & ~3
        streams[sname] = (moff + so, ss)

    toff, _ = streams["#~"]
    heap_sizes = dll[toff + 6]
    (valid,) = struct.unpack_from("<Q", dll, toff + 8)
    str_idx = 4 if (heap_sizes & 1) else 2
    guid_idx = 4 if (heap_sizes & 2) else 2
    blob_idx = 4 if (heap_sizes & 4) else 2

    p = toff + 24
    row_counts = {}
    for tid in range(64):
        if (valid >> tid) & 1:
            (row_counts[tid],) = struct.unpack_from("<I", dll, p)
            p += 4

    def t_idx(tid: int) -> int:
        return 4 if row_counts.get(tid, 0) >= 65536 else 2

    def coded(tids: list[int], bits: int) -> int:
        mx = max(row_counts.get(t, 0) for t in tids)
        return 4 if mx >= (1 << (16 - bits)) else 2

    rsizes = {
        0: 2 + str_idx + 3 * guid_idx,
        1: coded([0, 26, 35, 38], 2) + 2 * str_idx,
        2: 4 + 2 * str_idx + coded([2, 1, 27], 2) + t_idx(4) + t_idx(6),
        4: 2 + str_idx + blob_idx,
        6: 4 + 2 + 2 + str_idx + blob_idx + t_idx(8),
        8: 2 + 2 + str_idx,
        9: t_idx(2) + coded([2, 1, 27], 2),
        10: coded([2, 1, 26, 6, 27], 3) + str_idx + blob_idx,
        11: 2 + coded([4, 8, 23], 2) + blob_idx,
        12: coded([6, 4, 1, 2, 8, 9, 10, 0, 14, 23, 20, 17, 26, 27, 32, 35, 38, 39, 40, 42, 43, 44], 5)
        + coded([6, 10], 3)
        + blob_idx,
        13: coded([4, 8, 16], 2) + blob_idx,
        14: 2 + coded([2, 6, 32], 2) + blob_idx,
        15: 2 + 4 + t_idx(2),
        16: 4 + t_idx(4),
        17: blob_idx,
        18: t_idx(2) + t_idx(20),
        20: 2 + str_idx + coded([2, 1, 27], 2),
        21: t_idx(2) + t_idx(23),
        23: 2 + str_idx + blob_idx,
        24: 2 + t_idx(6) + coded([20, 23], 1),
        25: t_idx(2) + coded([6, 10], 1) + coded([6, 10], 1),
        26: str_idx,
        27: blob_idx,
        28: 2 + coded([4, 6], 1) + str_idx + t_idx(26),
        29: 4 + t_idx(4),
        32: 4 + 8 + 4 + blob_idx + 2 * str_idx,
        33: 4,
        34: 12,
        35: 8 + 4 + blob_idx + 2 * str_idx + blob_idx,
        36: 4,
        37: 12,
        38: 4 + str_idx + blob_idx,
        39: 4 + 4 + 2 * str_idx + coded([38, 35, 39], 2),
        40: 4 + 4 + str_idx + coded([38, 35, 39], 2),
    }
    for tid in range(40):
        if tid in row_counts:
            p += row_counts[tid] * rsizes[tid]

    str_off = streams["#Strings"][0]
    impl_sz = coded([38, 35, 39], 2)
    extracted = set()
    os.makedirs(out_dir, exist_ok=True)
    for _ in range(row_counts[40]):
        roff, _rflags = struct.unpack_from("<II", dll, p)
        p += 8
        nidx = struct.unpack_from("<I" if str_idx == 4 else "<H", dll, p)[0]
        p += str_idx + impl_sz
        nend = dll.index(b"\0", str_off + nidx)
        rname = dll[str_off + nidx : nend].decode("utf-8")
        if rname in WANT:
            (rlen,) = struct.unpack_from("<I", dll, res_off + roff)
            rbytes = dll[res_off + roff + 4 : res_off + roff + 4 + rlen]
            with open(os.path.join(out_dir, rname), "wb") as f:
                f.write(rbytes)
            extracted.add(rname)
    return extracted


def main() -> None:
    if len(sys.argv) != 3:
        sys.exit(f"usage: {sys.argv[0]} <dqxclarity.zip> <out-native-dir>")
    zip_path, out_dir = sys.argv[1], sys.argv[2]
    with zipfile.ZipFile(zip_path) as zf:
        exe = zf.read("dqxclarity/dqxclarity.exe")
    dll = extract_managed_dll(exe)
    got = extract_manifest_resources(dll, out_dir)
    missing = WANT - got
    if missing:
        raise RuntimeError(f"missing expected native DLLs: {sorted(missing)}")


if __name__ == "__main__":
    main()
