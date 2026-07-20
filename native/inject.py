#!/usr/bin/env python3
"""Load bluelock_native.dll into a running deadlock.exe by absolute path."""
from __future__ import annotations

import ctypes as ct
import hashlib
import os
import pathlib
import shutil
import sys
import unittest
import uuid

import pefile
from ctypes import wintypes as wt

SHARED_MAGIC = 0x4B4C5542
SHARED_VERSION = 10
IDENTITY_EXPORT = b"bluelock_build_identity"
IDENTITY_SIZE = 16
DEFAULT_BUILD_ID = bytes.fromhex("4146454442554c4b414645445f544c55")

kernel32 = ct.WinDLL("kernel32", use_last_error=True)
TH32CS_SNAPPROCESS = 0x00000002
TH32CS_SNAPMODULE = 0x00000008
TH32CS_SNAPMODULE32 = 0x00000010
PROCESS_CREATE_THREAD = 0x0002
PROCESS_QUERY_INFORMATION = 0x0400
PROCESS_VM_OPERATION = 0x0008
PROCESS_VM_WRITE = 0x0020
PROCESS_VM_READ = 0x0010
MEM_COMMIT = 0x1000
MEM_RESERVE = 0x2000
MEM_RELEASE = 0x8000
PAGE_READWRITE = 0x04
INFINITE = 0xFFFFFFFF
INVALID_HANDLE_VALUE = ct.c_void_p(-1).value
GENERIC_READ = 0x80000000
FILE_SHARE_READ = 0x00000001
OPEN_EXISTING = 3
FILE_ATTRIBUTE_NORMAL = 0x00000080
LPTHREAD_START_ROUTINE = ct.WINFUNCTYPE(wt.DWORD, wt.LPVOID)


class PROCESSENTRY32W(ct.Structure):
    _fields_ = [("dwSize", wt.DWORD), ("cntUsage", wt.DWORD), ("th32ProcessID", wt.DWORD),
                ("th32DefaultHeapID", ct.c_size_t), ("th32ModuleID", wt.DWORD),
                ("cntThreads", wt.DWORD), ("th32ParentProcessID", wt.DWORD),
                ("pcPriClassBase", ct.c_long), ("dwFlags", wt.DWORD), ("szExeFile", wt.WCHAR * 260)]


class MODULEENTRY32W(ct.Structure):
    _fields_ = [("dwSize", wt.DWORD), ("th32ModuleID", wt.DWORD), ("th32ProcessID", wt.DWORD),
                ("GlblcntUsage", wt.DWORD), ("ProccntUsage", wt.DWORD), ("modBaseAddr", ct.POINTER(ct.c_byte)),
                ("modBaseSize", wt.DWORD), ("hModule", wt.HMODULE), ("szModule", wt.WCHAR * 256),
                ("szExePath", wt.WCHAR * 260)]


class MEMORY_BASIC_INFORMATION(ct.Structure):
    _fields_ = [("BaseAddress", wt.LPVOID), ("AllocationBase", wt.LPVOID),
                ("AllocationProtect", wt.DWORD), ("PartitionId", wt.WORD),
                ("RegionSize", ct.c_size_t), ("State", wt.DWORD),
                ("Protect", wt.DWORD), ("Type", wt.DWORD)]


kernel32.CreateToolhelp32Snapshot.argtypes = [wt.DWORD, wt.DWORD]
kernel32.CreateToolhelp32Snapshot.restype = wt.HANDLE
kernel32.Process32FirstW.argtypes = [wt.HANDLE, ct.POINTER(PROCESSENTRY32W)]
kernel32.Process32FirstW.restype = wt.BOOL
kernel32.Process32NextW.argtypes = [wt.HANDLE, ct.POINTER(PROCESSENTRY32W)]
kernel32.Process32NextW.restype = wt.BOOL
kernel32.Module32FirstW.argtypes = [wt.HANDLE, ct.POINTER(MODULEENTRY32W)]
kernel32.Module32FirstW.restype = wt.BOOL
kernel32.Module32NextW.argtypes = [wt.HANDLE, ct.POINTER(MODULEENTRY32W)]
kernel32.Module32NextW.restype = wt.BOOL
kernel32.CloseHandle.argtypes = [wt.HANDLE]
kernel32.CloseHandle.restype = wt.BOOL
kernel32.OpenProcess.argtypes = [wt.DWORD, wt.BOOL, wt.DWORD]
kernel32.OpenProcess.restype = wt.HANDLE
kernel32.VirtualAllocEx.argtypes = [wt.HANDLE, wt.LPVOID, ct.c_size_t, wt.DWORD, wt.DWORD]
kernel32.VirtualAllocEx.restype = wt.LPVOID
kernel32.VirtualFreeEx.argtypes = [wt.HANDLE, wt.LPVOID, ct.c_size_t, wt.DWORD]
kernel32.VirtualFreeEx.restype = wt.BOOL
kernel32.WriteProcessMemory.argtypes = [wt.HANDLE, wt.LPVOID, wt.LPCVOID, ct.c_size_t, ct.POINTER(ct.c_size_t)]
kernel32.WriteProcessMemory.restype = wt.BOOL
kernel32.ReadProcessMemory.argtypes = [wt.HANDLE, wt.LPCVOID, wt.LPVOID, ct.c_size_t, ct.POINTER(ct.c_size_t)]
kernel32.ReadProcessMemory.restype = wt.BOOL
kernel32.CreateRemoteThread.argtypes = [wt.HANDLE, wt.LPVOID, ct.c_size_t, LPTHREAD_START_ROUTINE, wt.LPVOID, wt.DWORD, ct.POINTER(wt.DWORD)]
kernel32.CreateRemoteThread.restype = wt.HANDLE
kernel32.WaitForSingleObject.argtypes = [wt.HANDLE, wt.DWORD]
kernel32.WaitForSingleObject.restype = wt.DWORD
kernel32.GetExitCodeThread.argtypes = [wt.HANDLE, ct.POINTER(wt.DWORD)]
kernel32.GetExitCodeThread.restype = wt.BOOL
kernel32.GetModuleHandleW.argtypes = [wt.LPCWSTR]
kernel32.GetModuleHandleW.restype = wt.HMODULE
kernel32.GetProcAddress.argtypes = [wt.HMODULE, wt.LPCSTR]
kernel32.GetProcAddress.restype = wt.LPVOID
kernel32.VirtualQuery.argtypes = [wt.LPCVOID, ct.POINTER(MEMORY_BASIC_INFORMATION), ct.c_size_t]
kernel32.VirtualQuery.restype = ct.c_size_t
kernel32.GetModuleFileNameW.argtypes = [wt.HMODULE, wt.LPWSTR, wt.DWORD]
kernel32.GetModuleFileNameW.restype = wt.DWORD
kernel32.CreateFileW.argtypes = [wt.LPCWSTR, wt.DWORD, wt.DWORD, wt.LPVOID, wt.DWORD, wt.DWORD, wt.HANDLE]
kernel32.CreateFileW.restype = wt.HANDLE


def fail(message: str) -> None:
    raise OSError(f"{message} (WinError {ct.get_last_error()})")


def invalid_handle(handle: int | None) -> bool:
    return handle is None or handle == 0 or handle == INVALID_HANDLE_VALUE


def find_pid(name: str) -> int | None:
    snap = kernel32.CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0)
    if invalid_handle(snap): fail("CreateToolhelp32Snapshot(processes)")
    try:
        entry = PROCESSENTRY32W(); entry.dwSize = ct.sizeof(entry)
        ok = kernel32.Process32FirstW(snap, ct.byref(entry))
        while ok:
            if entry.szExeFile.lower() == name.lower(): return entry.th32ProcessID
            ok = kernel32.Process32NextW(snap, ct.byref(entry))
    finally:
        kernel32.CloseHandle(snap)
    return None


def module_info(pid: int, filename: str) -> tuple[int, pathlib.Path] | None:
    snap = kernel32.CreateToolhelp32Snapshot(TH32CS_SNAPMODULE | TH32CS_SNAPMODULE32, pid)
    if invalid_handle(snap): fail("CreateToolhelp32Snapshot(modules)")
    try:
        entry = MODULEENTRY32W(); entry.dwSize = ct.sizeof(entry)
        ok = kernel32.Module32FirstW(snap, ct.byref(entry))
        while ok:
            if entry.szModule.lower() == filename.lower():
                base = ct.cast(entry.modBaseAddr, ct.c_void_p).value
                if base:
                    return base, pathlib.Path(entry.szExePath)
            ok = kernel32.Module32NextW(snap, ct.byref(entry))
    finally:
        kernel32.CloseHandle(snap)
    return None


def module_base(pid: int, filename: str) -> int | None:
    info = module_info(pid, filename)
    return info[0] if info is not None else None


def module_filename(module: int) -> str:
    size = 260
    while True:
        buffer = ct.create_unicode_buffer(size)
        length = kernel32.GetModuleFileNameW(ct.c_void_p(module), buffer, size)
        if not length: fail("GetModuleFileNameW")
        if length < size - 1:
            return buffer.value
        size *= 2


def sha256(path: pathlib.Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


class LockedReadFile:
    # FILE_SHARE_READ deliberately denies FILE_SHARE_WRITE and FILE_SHARE_DELETE.
    # Holding this handle protects canonical bluelock_native.dll from validation
    # through LoadLibraryW and post-load verification without changing its name;
    # aim_hook.as intentionally looks up that canonical module filename.
    def __init__(self, path: pathlib.Path) -> None:
        self.path = path
        self.handle: int | None = None

    def __enter__(self) -> "LockedReadFile":
        self.handle = kernel32.CreateFileW(str(self.path), GENERIC_READ, FILE_SHARE_READ,
                                           None, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, None)
        if invalid_handle(self.handle): fail(f"CreateFileW({self.path})")
        return self

    def __exit__(self, *_: object) -> None:
        if self.handle is not None:
            kernel32.CloseHandle(self.handle)
            self.handle = None


def immutable_snapshot(dll: pathlib.Path) -> pathlib.Path:
    # Keep content-addressed snapshots rather than temporary files: an injected
    # process has a process-lifetime image mapping and must never lose its source
    # path to an eager temp-file cleanup. The canonical DLL is locked by caller.
    digest = sha256(dll)
    directory = dll.with_name("validated")
    directory.mkdir(exist_ok=True)
    snapshot = directory / f"bluelock_native.{digest}.dll"
    if snapshot.exists():
        if sha256(snapshot).lower() != digest.lower():
            raise RuntimeError(f"validated snapshot name collision: {snapshot}")
        return snapshot
    candidate = directory / f".{snapshot.name}.{os.getpid()}.{uuid.uuid4().hex}.candidate"
    try:
        shutil.copyfile(dll, candidate)
        if sha256(candidate).lower() != digest.lower():
            raise RuntimeError("canonical DLL changed while creating its immutable snapshot")
        try:
            os.replace(candidate, snapshot)
        except FileExistsError:
            if sha256(snapshot).lower() != digest.lower():
                raise RuntimeError(f"validated snapshot name collision: {snapshot}")
    finally:
        candidate.unlink(missing_ok=True)
    return snapshot


def _local_exported_bytes_from_pe(pe: pefile.PE, raw_file: bytes, dll: pathlib.Path,
                                  name: bytes, size: int) -> tuple[int, bytes]:
    if size <= 0:
        raise RuntimeError("export byte range must be non-empty")
    if pe.FILE_HEADER.Machine != 0x8664 or not (pe.FILE_HEADER.Characteristics & 0x2000):
        raise RuntimeError(f"{dll.name} is not a PE32+ x64 DLL")
    rva = next((symbol.address for symbol in pe.DIRECTORY_ENTRY_EXPORT.symbols if symbol.name == name), None)
    if rva is None:
        raise RuntimeError(f"{dll.name} has no {name.decode()} export")
    for section in pe.sections:
        section_rva = section.VirtualAddress
        mapped_size = max(section.Misc_VirtualSize, section.SizeOfRawData)
        raw_start = section.PointerToRawData
        raw_size = section.SizeOfRawData
        if (rva >= section_rva and rva + size <= section_rva + mapped_size
                and rva - section_rva <= raw_size
                and size <= raw_size - (rva - section_rva)):
            offset = raw_start + (rva - section_rva)
            if (offset + size <= raw_start + raw_size
                    and offset + size <= len(raw_file)):
                return rva, raw_file[offset:offset + size]
    raise RuntimeError(f"{dll.name} {name.decode()} export range is outside one section's raw data")


def local_exported_bytes(dll: pathlib.Path, name: bytes, size: int) -> tuple[int, bytes]:
    raw_file = dll.read_bytes()
    pe = pefile.PE(data=raw_file, fast_load=False)
    try:
        return _local_exported_bytes_from_pe(pe, raw_file, dll, name, size)
    finally:
        pe.close()


def validated_local_header(dll: pathlib.Path) -> tuple[int, int, int, bytes, str]:
    raw_file = dll.read_bytes()
    pe = pefile.PE(data=raw_file, fast_load=False)
    try:
        rva, raw = _local_exported_bytes_from_pe(pe, raw_file, dll, b"bluelock_shared_state", 8)
        _, identity = _local_exported_bytes_from_pe(pe, raw_file, dll, IDENTITY_EXPORT, IDENTITY_SIZE)
    finally:
        pe.close()
    magic, version = int.from_bytes(raw[:4], "little"), int.from_bytes(raw[4:], "little")
    if magic != SHARED_MAGIC or version != SHARED_VERSION:
        raise RuntimeError(f"{dll.name} ABI is magic=0x{magic:08X} version={version}, expected magic=0x{SHARED_MAGIC:08X} version={SHARED_VERSION}")
    if identity == DEFAULT_BUILD_ID:
        raise RuntimeError(f"{dll.name} uses the forbidden ad-hoc default build identity")
    return rva, magic, version, identity, hashlib.sha256(raw_file).hexdigest()


def read_remote(process: int, address: int, size: int) -> bytes:
    buffer = (ct.c_ubyte * size)()
    got = ct.c_size_t()
    if not kernel32.ReadProcessMemory(process, ct.c_void_p(address), buffer, size, ct.byref(got)) or got.value != size:
        fail(f"ReadProcessMemory(0x{address:X}, {size})")
    return bytes(buffer)


def _u16(data: bytes, offset: int) -> int:
    return int.from_bytes(data[offset:offset + 2], "little")


def _u32(data: bytes, offset: int) -> int:
    return int.from_bytes(data[offset:offset + 4], "little")


def remote_export_rva(reader: object, base: int, name: bytes, size: int = 1) -> int:
    # Resolve from the target's mapped PE, not a local image/RVA assumption.
    # size lets callers require the entire exported object range to be mapped.
    # reader(address, size) -> bytes enables focused pure tests.
    if size <= 0:
        raise RuntimeError("remote export byte range must be non-empty")
    max_name_length = 1024
    max_header_size = 0x100000
    u64_max = (1 << 64) - 1

    def checked_address(offset: int, size: int) -> int:
        if offset < 0 or size < 0 or offset > u64_max - size or base > u64_max - offset:
            raise RuntimeError("remote PE address overflows")
        return base + offset

    def read_exact(address: int, size: int) -> bytes:
        data = reader(address, size)
        if not isinstance(data, bytes) or len(data) != size:
            raise RuntimeError("remote PE read is truncated")
        return data

    dos = read_exact(checked_address(0, 64), 64)
    if dos[:2] != b"MZ": raise RuntimeError("remote module lacks MZ header")
    nt_offset = _u32(dos, 0x3C)
    # Bound all reads made before SizeOfImage/SizeOfHeaders are trustworthy.
    if nt_offset < 0x40 or nt_offset > max_header_size - 24:
        raise RuntimeError("remote PE e_lfanew is invalid")
    nt = read_exact(checked_address(nt_offset, 24), 24)
    if (nt[:4] != b"PE\0\0" or _u16(nt, 4) != 0x8664
            or not (_u16(nt, 22) & 0x2000)):
        raise RuntimeError("remote module is not a PE32+ x64 DLL")
    optional_size = _u16(nt, 20)
    optional_offset = nt_offset + 24
    if optional_size < 120 or optional_offset > max_header_size - optional_size:
        raise RuntimeError("remote optional header is truncated")
    optional = read_exact(checked_address(optional_offset, optional_size), optional_size)
    if _u16(optional, 0) != 0x20B: raise RuntimeError("remote module is not PE32+")
    image_size = _u32(optional, 56)
    headers_size = _u32(optional, 60)
    header_end = optional_offset + optional_size
    if (headers_size < header_end or headers_size > max_header_size
            or image_size < headers_size):
        raise RuntimeError("remote PE headers are invalid")
    directory_count = _u32(optional, 108)
    if directory_count <= 0: raise RuntimeError("remote module has no export data directory")
    export_rva, export_size = _u32(optional, 112), _u32(optional, 116)

    def in_image(rva: int, size: int) -> bool:
        return rva <= image_size and size <= image_size - rva

    if (image_size < 0x1000 or not export_rva or export_size < 40
            or not in_image(export_rva, export_size)):
        raise RuntimeError("remote export directory is invalid")
    directory = read_exact(checked_address(export_rva, 40), 40)
    function_count, count = _u32(directory, 20), _u32(directory, 24)
    functions_rva, names_rva, ordinals_rva = _u32(directory, 28), _u32(directory, 32), _u32(directory, 36)
    max_exports = 65536
    if (count == 0 or count > max_exports or function_count == 0 or function_count > max_exports
            or not in_image(functions_rva, function_count * 4)
            or not in_image(names_rva, count * 4)
            or not in_image(ordinals_rva, count * 2)):
        raise RuntimeError("remote export tables are invalid")

    def export_name(name_rva: int) -> bytes:
        if name_rva >= image_size: raise RuntimeError("remote export name RVA is invalid")
        result = bytearray()
        while len(result) < max_name_length:
            remaining_image = image_size - (name_rva + len(result))
            if remaining_image <= 0: break
            chunk = read_exact(checked_address(name_rva + len(result), min(64, max_name_length - len(result), remaining_image)), min(64, max_name_length - len(result), remaining_image))
            terminator = chunk.find(b"\0")
            if terminator >= 0:
                result.extend(chunk[:terminator])
                return bytes(result)
            result.extend(chunk)
        raise RuntimeError("remote export name is unterminated or too long")

    for index in range(count):
        name_rva = _u32(read_exact(checked_address(names_rva + index * 4, 4), 4), 0)
        if export_name(name_rva) == name:
            ordinal = _u16(read_exact(checked_address(ordinals_rva + index * 2, 2), 2), 0)
            if ordinal >= function_count: raise RuntimeError("remote export ordinal is invalid")
            function_rva = _u32(read_exact(checked_address(functions_rva + ordinal * 4, 4), 4), 0)
            if not function_rva or not in_image(function_rva, size):
                raise RuntimeError("remote export points outside the mapped image")
            if export_rva <= function_rva < export_rva + export_size:
                raise RuntimeError("remote export is forwarded")
            return function_rva
    raise RuntimeError(f"remote module has no {name.decode()} export")


def remote_build_identity(process: int, base: int) -> bytes:
    identity_rva = remote_export_rva(
        lambda address, size: read_remote(process, address, size), base, IDENTITY_EXPORT, IDENTITY_SIZE)
    identity = read_remote(process, base + identity_rva, IDENTITY_SIZE)
    if identity == DEFAULT_BUILD_ID: raise RuntimeError("remote module uses the forbidden ad-hoc default build identity")
    return identity


class RemoteExportTests(unittest.TestCase):
    def mapped_export(self) -> tuple[int, bytearray, object]:
        base = 0x180000000; image = bytearray(0x3000)
        image[:2] = b"MZ"; image[0x3C:0x40] = (0x80).to_bytes(4, "little")
        image[0x80:0x84] = b"PE\0\0"; image[0x84:0x86] = (0x8664).to_bytes(2, "little")
        image[0x96:0x98] = (0x2000).to_bytes(2, "little"); image[0x94:0x96] = (0xF0).to_bytes(2, "little")
        optional = 0x98; image[optional:optional + 2] = (0x20B).to_bytes(2, "little")
        image[optional + 56:optional + 60] = (len(image)).to_bytes(4, "little")
        image[optional + 108:optional + 112] = (16).to_bytes(4, "little")
        image[optional + 112:optional + 116] = (0x400).to_bytes(4, "little"); image[optional + 116:optional + 120] = (0x80).to_bytes(4, "little")
        directory = 0x400; image[directory + 20:directory + 24] = (1).to_bytes(4, "little"); image[directory + 24:directory + 28] = (1).to_bytes(4, "little")
        image[directory + 28:directory + 32] = (0x500).to_bytes(4, "little"); image[directory + 32:directory + 36] = (0x600).to_bytes(4, "little"); image[directory + 36:directory + 40] = (0x700).to_bytes(4, "little")
        image[0x500:0x504] = (0x900).to_bytes(4, "little"); image[0x600:0x604] = (0x800).to_bytes(4, "little"); image[0x800:0x800 + len(IDENTITY_EXPORT) + 1] = IDENTITY_EXPORT + b"\0"
        reader = lambda address, size: bytes(image[address - base:address - base + size])
        image[optional + 60:optional + 64] = (0x400).to_bytes(4, "little")
        return base, image, reader

    def test_resolves_identity_from_mapped_pe(self) -> None:
        base, _, reader = self.mapped_export()
        self.assertEqual(remote_export_rva(reader, base, IDENTITY_EXPORT), 0x900)

    def test_resolves_name_ending_at_image_boundary(self) -> None:
        base, image, _ = self.mapped_export()
        name_rva = len(image) - len(IDENTITY_EXPORT) - 1
        image[0x600:0x604] = name_rva.to_bytes(4, "little")
        image[name_rva:] = IDENTITY_EXPORT + b"\0"
        reader = lambda address, size: bytes(image[address - base:address - base + size])
        self.assertEqual(remote_export_rva(reader, base, IDENTITY_EXPORT), 0x900)

    def test_requires_entire_identity_range_in_image(self) -> None:
        base, image, _ = self.mapped_export()
        reader = lambda address, size: bytes(image[address - base:address - base + size])
        image[0x500:0x504] = (len(image) - 1).to_bytes(4, "little")
        with self.assertRaisesRegex(RuntimeError, "outside the mapped image"):
            remote_export_rva(reader, base, IDENTITY_EXPORT, IDENTITY_SIZE)
        image[0x500:0x504] = (len(image) - IDENTITY_SIZE).to_bytes(4, "little")
        self.assertEqual(
            remote_export_rva(reader, base, IDENTITY_EXPORT, IDENTITY_SIZE),
            len(image) - IDENTITY_SIZE)

    def test_rejects_nt_headers_outside_declared_headers_or_image(self) -> None:
        base, image, _ = self.mapped_export()
        image[0x3C:0x40] = (0x1200).to_bytes(4, "little")
        image[0x1200:0x1204] = b"PE\0\0"
        image[0x1204:0x1206] = (0x8664).to_bytes(2, "little")
        image[0x1214:0x1216] = (0xF0).to_bytes(2, "little")
        image[0x1216:0x1218] = (0x2000).to_bytes(2, "little")
        image[0x1218:0x121A] = (0x20B).to_bytes(2, "little")
        # The NT/optional headers are mapped but lie beyond both claimed PE
        # extents; parser reads must not trust their fields before this check.
        image[0x1250:0x1254] = (0x1000).to_bytes(4, "little")
        image[0x1254:0x1258] = (0x400).to_bytes(4, "little")
        reader = lambda address, size: bytes(image[address - base:address - base + size])
        with self.assertRaisesRegex(RuntimeError, "headers"):
            remote_export_rva(reader, base, IDENTITY_EXPORT)

    def test_rejects_truncated_and_overflowing_header_addresses(self) -> None:
        base, image, _ = self.mapped_export()
        image[0x3C:0x40] = (0xFFFFF8).to_bytes(4, "little")
        reader = lambda address, size: bytes(image[address - base:address - base + size])
        with self.assertRaisesRegex(RuntimeError, "e_lfanew"):
            remote_export_rva(reader, base, IDENTITY_EXPORT)
        overflow_dos = bytearray(64)
        overflow_dos[:2] = b"MZ"
        overflow_dos[0x3C:0x40] = (0x40).to_bytes(4, "little")
        with self.assertRaisesRegex(RuntimeError, "overflows"):
            remote_export_rva(lambda _address, size: bytes(overflow_dos[:size]), (1 << 64) - 32, IDENTITY_EXPORT)

    def test_rejects_missing_export_directory_count(self) -> None:
        base, image, reader = self.mapped_export()
        image[0x98 + 108:0x98 + 112] = (0).to_bytes(4, "little")
        with self.assertRaisesRegex(RuntimeError, "no export data directory"):
            remote_export_rva(reader, base, IDENTITY_EXPORT)

    def test_rejects_malformed_arrays_and_ordinal(self) -> None:
        base, image, reader = self.mapped_export()
        image[0x400 + 32:0x400 + 36] = (0x2FFF).to_bytes(4, "little")
        with self.assertRaisesRegex(RuntimeError, "tables"):
            remote_export_rva(reader, base, IDENTITY_EXPORT)
        base, image, reader = self.mapped_export()
        image[0x700:0x702] = (1).to_bytes(2, "little")
        with self.assertRaisesRegex(RuntimeError, "ordinal"):
            remote_export_rva(reader, base, IDENTITY_EXPORT)

    def test_rejects_forwarded_export(self) -> None:
        base, image, reader = self.mapped_export()
        image[0x500:0x504] = (0x420).to_bytes(4, "little")
        with self.assertRaisesRegex(RuntimeError, "forwarded"):
            remote_export_rva(reader, base, IDENTITY_EXPORT)


def remote_load_library_w(pid: int) -> int:
    local_kernel32 = kernel32.GetModuleHandleW("kernel32.dll")
    if not local_kernel32: fail("GetModuleHandleW(kernel32.dll)")
    local_load_library = kernel32.GetProcAddress(local_kernel32, b"LoadLibraryW")
    if not local_load_library: fail("GetProcAddress(LoadLibraryW)")

    # GetProcAddress follows forwarded exports. Find the actual allocation that
    # owns the resulting code address instead of assuming it remains kernel32.
    mbi = MEMORY_BASIC_INFORMATION()
    if kernel32.VirtualQuery(ct.c_void_p(local_load_library), ct.byref(mbi), ct.sizeof(mbi)) != ct.sizeof(mbi):
        fail("VirtualQuery(LoadLibraryW)")
    local_base = ct.cast(mbi.AllocationBase, ct.c_void_p).value
    if not local_base:
        raise RuntimeError("LoadLibraryW has no local allocation base")
    owner_name = pathlib.PureWindowsPath(module_filename(local_base)).name
    if not owner_name:
        raise RuntimeError("could not determine the LoadLibraryW owner module name")
    remote_base = module_base(pid, owner_name)
    if not remote_base:
        raise RuntimeError(f"{owner_name} was not present in the target module snapshot")
    offset = local_load_library - local_base
    if offset < 0:
        raise RuntimeError("LoadLibraryW precedes its local owner allocation base")
    return remote_base + offset


def main() -> int:
    dll = pathlib.Path(__file__).resolve().with_name("bluelock_native.dll")
    if not dll.is_file():
        print(f"ERROR: build the DLL first: {dll}", file=sys.stderr); return 2
    try:
        # Lock the canonical path before copying/validating it. The target must
        # load this canonical basename because aim_hook.as looks it up by name.
        canonical_lock = LockedReadFile(dll)
        canonical_lock.__enter__()
        desired_snapshot = immutable_snapshot(dll)
        with LockedReadFile(desired_snapshot):
            snapshot_rva, snapshot_magic, snapshot_version, snapshot_identity, snapshot_hash = validated_local_header(desired_snapshot)
        # Validate the exact canonical file passed to LoadLibraryW while its
        # deny-write/deny-delete handle remains open, then require byte identity
        # with the retained immutable snapshot used for already-loaded checks.
        shared_rva, desired_magic, desired_version, desired_identity, desired_hash = validated_local_header(dll)
        if (shared_rva, desired_magic, desired_version, desired_identity, desired_hash.lower()) != (
                snapshot_rva, snapshot_magic, snapshot_version, snapshot_identity, snapshot_hash.lower()):
            raise RuntimeError("canonical DLL differs from its immutable validated snapshot")
    except (OSError, pefile.PEFormatError, RuntimeError) as error:
        if 'canonical_lock' in locals(): canonical_lock.__exit__()
        print(
            f"ERROR: local {dll.name} is not the required ABI v{SHARED_VERSION} ({error}). "
            "Exit Deadlock, run `py safefirstlock\\native\\build.py --promote`, then restart before injecting.",
            file=sys.stderr)
        return 4
    pid = find_pid("deadlock.exe")
    if pid is None:
        canonical_lock.__exit__()
        print("ERROR: deadlock.exe is not running.", file=sys.stderr); return 3
    access = PROCESS_CREATE_THREAD | PROCESS_QUERY_INFORMATION | PROCESS_VM_OPERATION | PROCESS_VM_WRITE | PROCESS_VM_READ
    process = kernel32.OpenProcess(access, False, pid)
    if invalid_handle(process):
        canonical_lock.__exit__()
        fail("OpenProcess (run this script at the same elevation as Deadlock)")
    try:
        loaded = module_info(pid, dll.name)
        if loaded is not None:
            loaded_base, loaded_path = loaded
            try:
                remote_identity = remote_build_identity(process, loaded_base)
            except RuntimeError as error:
                print(f"ERROR: {dll.name} is already loaded but its mapped image has no valid build identity ({error}). Exit Deadlock and restart before injecting.", file=sys.stderr)
                return 4
            if remote_identity != desired_identity:
                print(f"ERROR: {dll.name} is already loaded with mapped build ID {remote_identity.hex()}, desired local build ID is {desired_identity.hex()}. Exit Deadlock, promote the desired DLL if needed, then restart before injecting.", file=sys.stderr)
                return 4
            # The shared-state RVA comes from the validated local ABI export;
            # build identity above was independently resolved from the remote PE.
            remote_magic = int.from_bytes(read_remote(process, loaded_base + shared_rva, 4), "little")
            remote_version = int.from_bytes(read_remote(process, loaded_base + shared_rva + 4, 4), "little")
            if remote_magic != desired_magic or remote_version != desired_version:
                print(f"ERROR: {dll.name} is already loaded with ABI magic=0x{remote_magic:08X} version={remote_version}; desired local header is magic=0x{desired_magic:08X} version={desired_version}. Exit Deadlock, run `py safefirstlock\\native\\build.py --promote`, then restart before injecting.", file=sys.stderr)
                return 4
            print(f"OK: {dll.name} is already loaded from {loaded_path} with matching mapped build ID {desired_identity.hex()} and ABI v{remote_version} in deadlock.exe (pid {pid}); no action taken.")
            return 0
        payload = (str(dll) + "\0").encode("utf-16-le")
        remote = kernel32.VirtualAllocEx(process, None, len(payload), MEM_RESERVE | MEM_COMMIT, PAGE_READWRITE)
        if not remote: fail("VirtualAllocEx")
        try:
            written = ct.c_size_t()
            if not kernel32.WriteProcessMemory(process, remote, payload, len(payload), ct.byref(written)) or written.value != len(payload): fail("WriteProcessMemory")
            start_address = remote_load_library_w(pid)
            start_routine = ct.cast(ct.c_void_p(start_address), LPTHREAD_START_ROUTINE)
            thread = kernel32.CreateRemoteThread(process, None, 0, start_routine, remote, 0, None)
            if invalid_handle(thread): fail("CreateRemoteThread(LoadLibraryW)")
            try:
                if kernel32.WaitForSingleObject(thread, INFINITE) != 0: fail("WaitForSingleObject")
                result = wt.DWORD()
                if not kernel32.GetExitCodeThread(thread, ct.byref(result)):
                    fail("GetExitCodeThread(LoadLibraryW)")
                # LoadLibraryW returns HMODULE, but the thread exit code is only
                # DWORD. On x64 it proves success when nonzero, never an address.
                if not result.value:
                    raise RuntimeError("LoadLibraryW remote thread returned zero")
            finally:
                kernel32.CloseHandle(thread)
        finally:
            if not kernel32.VirtualFreeEx(process, remote, 0, MEM_RELEASE): fail("VirtualFreeEx")

        loaded = module_info(pid, dll.name)
        if loaded is None:
            raise RuntimeError(f"LoadLibraryW succeeded but {dll.name} was absent from the target module snapshot")
        loaded_base, loaded_path = loaded
        remote_identity = remote_build_identity(process, loaded_base)
        if remote_identity != desired_identity:
            raise RuntimeError(f"injected {dll.name} mapped build ID is {remote_identity.hex()}, desired local build ID is {desired_identity.hex()}")
        remote_magic = int.from_bytes(read_remote(process, loaded_base + shared_rva, 4), "little")
        remote_version = int.from_bytes(read_remote(process, loaded_base + shared_rva + 4, 4), "little")
        if remote_magic != desired_magic or remote_version != desired_version:
            raise RuntimeError(
                f"injected {dll.name} header is magic=0x{remote_magic:08X} version={remote_version}; "
                f"desired local header is magic=0x{desired_magic:08X} version={desired_version}")
    finally:
        kernel32.CloseHandle(process)
        canonical_lock.__exit__()
    print(f"OK: injected canonical {dll} into deadlock.exe (pid {pid}) after validating retained snapshot {desired_snapshot.name}, with matching mapped build ID {desired_identity.hex()} and ABI v{desired_version}. Restart the script only to verify idempotent module detection.")
    return 0


if __name__ == "__main__":
    if "--self-test" in sys.argv:
        sys.argv.remove("--self-test")
        raise SystemExit(0 if unittest.main(argv=[sys.argv[0]], exit=False).result.wasSuccessful() else 1)
    raise SystemExit(main())
