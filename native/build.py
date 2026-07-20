#!/usr/bin/env python3
"""Build or safely promote the x64 native companion."""
from __future__ import annotations

import argparse
import hashlib
import os
import pathlib
import re
import secrets
import shutil
import subprocess
import sys
import tempfile
import time
import unittest
from unittest import mock

import pefile

ROOT = pathlib.Path(__file__).resolve().parent
PROJECT = ROOT.parents[1]
ZIG = PROJECT / "analysis_tools" / "toolchains" / "zig" / "current" / "zig.exe"
SOURCE = ROOT / "bluelock_native.cpp"
SAMPLE_SOURCE = ROOT / "bluelock_sample_probe.S"
DLL = ROOT / "bluelock_native.dll"
STAGING_DLL = ROOT / f"bluelock_native.build.{os.getpid()}.dll"
NEXT_DLL = ROOT / "bluelock_native.next.dll"
RVAS = ROOT / "generated_rvas.txt"
AIM_HOOK = ROOT.parent / "features" / "combat" / "aim_hook.as"
VERSION = 10
MAGIC = 0x4B4C5542
SHARED_SIZE = 768
IDENTITY_EXPORT = b"bluelock_build_identity"
IDENTITY_SIZE = 16
# Matches the ad-hoc C++ fallback. build.py must never emit this value.
DEFAULT_BUILD_ID = bytes.fromhex("4146454442554c4b414645445f544c55")
SHARED_RVA_PATTERN = re.compile(r"(?m)^const uint64 SHARED_STATE_RVA = (?:0|0x[0-9A-Fa-f]+);$")


def exports(dll: pathlib.Path) -> dict[bytes, int]:
    pe = pefile.PE(str(dll), fast_load=False)
    try:
        if pe.FILE_HEADER.Machine != 0x8664 or not (pe.FILE_HEADER.Characteristics & 0x2000):
            raise RuntimeError(f"{dll} is not a PE32+ x64 DLL")
        return {symbol.name: symbol.address for symbol in pe.DIRECTORY_ENTRY_EXPORT.symbols if symbol.name}
    finally:
        pe.close()


def export_rva(dll: pathlib.Path, name: bytes) -> int:
    value = exports(dll).get(name)
    if value is None:
        raise RuntimeError(f"{dll} is missing export: {name.decode()}")
    return value


def _exported_bytes_from_pe(pe: pefile.PE, raw_file: bytes, dll: pathlib.Path,
                            name: bytes, size: int) -> tuple[int, bytes]:
    if size <= 0:
        raise RuntimeError("export byte range must be non-empty")
    if pe.FILE_HEADER.Machine != 0x8664 or not (pe.FILE_HEADER.Characteristics & 0x2000):
        raise RuntimeError(f"{dll} is not a PE32+ x64 DLL")
    rva = next((symbol.address for symbol in pe.DIRECTORY_ENTRY_EXPORT.symbols if symbol.name == name), None)
    if rva is None:
        raise RuntimeError(f"{dll} is missing export: {name.decode()}")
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
    raise RuntimeError(f"{dll} {name.decode()} export range is outside one section's raw data")


def exported_bytes(dll: pathlib.Path, name: bytes, size: int) -> tuple[int, bytes]:
    raw_file = dll.read_bytes()
    pe = pefile.PE(data=raw_file, fast_load=False)
    try:
        return _exported_bytes_from_pe(pe, raw_file, dll, name, size)
    finally:
        pe.close()


def state_header(dll: pathlib.Path) -> tuple[int, int, int]:
    rva, raw = exported_bytes(dll, b"bluelock_shared_state", 8)
    return rva, int.from_bytes(raw[:4], "little"), int.from_bytes(raw[4:], "little")


def build_identity(dll: pathlib.Path) -> tuple[int, bytes]:
    rva, identity = exported_bytes(dll, IDENTITY_EXPORT, IDENTITY_SIZE)
    if identity == DEFAULT_BUILD_ID:
        raise RuntimeError(f"{dll} uses the forbidden ad-hoc default build identity")
    return rva, identity


def identity_text(identity: bytes) -> str:
    if len(identity) != IDENTITY_SIZE:
        raise RuntimeError("invalid build identity length")
    return identity.hex()


def sha256(path: pathlib.Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def validate_abi(dll: pathlib.Path, expected_hash: str | None = None) -> tuple[int, str, bytes]:
    raw_file = dll.read_bytes()
    pe = pefile.PE(data=raw_file, fast_load=False)
    try:
        rva, state = _exported_bytes_from_pe(pe, raw_file, dll, b"bluelock_shared_state", 8)
        _, identity = _exported_bytes_from_pe(pe, raw_file, dll, IDENTITY_EXPORT, IDENTITY_SIZE)
    finally:
        pe.close()
    magic, version = int.from_bytes(state[:4], "little"), int.from_bytes(state[4:], "little")
    if identity == DEFAULT_BUILD_ID:
        raise RuntimeError(f"{dll} uses the forbidden ad-hoc default build identity")
    digest = hashlib.sha256(raw_file).hexdigest()
    if magic != MAGIC or version != VERSION:
        raise RuntimeError(f"{dll} ABI is magic=0x{magic:08X} version={version}, expected magic=0x{MAGIC:08X} version={VERSION}")
    if expected_hash is not None and digest.lower() != expected_hash.lower():
        raise RuntimeError(f"{dll} SHA-256 does not match generated_rvas.txt")
    return rva, digest, identity


def aim_hook_with_rva(rva: int) -> str:
    source = AIM_HOOK.read_text(encoding="utf-8")
    updated, replacements = SHARED_RVA_PATTERN.subn(f"const uint64 SHARED_STATE_RVA = 0x{rva:X};", source)
    if replacements != 1:
        raise RuntimeError(f"expected exactly one SHARED_STATE_RVA declaration in {AIM_HOOK}, found {replacements}")
    return updated


def write_text_atomic(path: pathlib.Path, content: str) -> None:
    temporary = path.with_name(f".{path.name}.{os.getpid()}.tmp")
    try:
        temporary.write_text(content, encoding="utf-8")
        os.replace(temporary, path)
    finally:
        temporary.unlink(missing_ok=True)


def replace_with_retry(source: pathlib.Path, destination: pathlib.Path) -> None:
    last_error: PermissionError | None = None
    for _ in range(20):
        try:
            os.replace(source, destination)
            return
        except PermissionError as error:
            last_error = error
            time.sleep(0.1)
    assert last_error is not None
    raise last_error


def remove_with_retry(path: pathlib.Path) -> None:
    last_error: PermissionError | None = None
    for _ in range(20):
        try:
            path.unlink()
            return
        except FileNotFoundError:
            return
        except PermissionError as error:
            last_error = error
            time.sleep(0.1)
    assert last_error is not None
    raise last_error


def artifact_text(rva: int, digest: str, identity: bytes, artifact: pathlib.Path) -> str:
    return (
        "# Generated by native/build.py. Do not edit.\n"
        f"# Deployable artifact: {artifact.name}. This metadata and aim_hook.as describe this exact PE.\n"
        "# bluelock_shared_state layout: magic@0 version@4 published_index@8 published_generation@12 slot0(enabled@16,pitch@20,yaw@24) slot1(enabled@28,pitch@32,yaw@36) status@40 error@44 telemetry_sequence@48 failure_count@52 apply_count@56 base_apply_count@64 camera_apply_count@72 last_cmd@80 last_base_angle@88 last_camera_angle@96 base_before_pitch@104 base_before_yaw@108 base_after_pitch@112 base_after_yaw@116 camera_before_pitch@120 camera_before_yaw@124 camera_after_pitch@128 camera_after_yaw@132 failure_mask@136 failure_stage@140 history_count@144 history_valid_entries@148 history_updated_entries@152 history_failure_count@156 last_history_entry@160 history_before_pitch_delta@168 history_before_yaw_delta@172 history_after_pitch_delta@176 history_after_yaw_delta@180 pre_history_owner@184 pre_history_vector@192 pre_history_count@200 pre_history_valid_entries@204 pre_history_updated_entries@208 pre_history_failure_count@212 pre_last_history_entry@216 pre_history_before_pitch_delta@224 pre_history_before_yaw_delta@228 pre_history_after_pitch_delta@232 pre_history_after_yaw_delta@236 pre_base_after_pitch@240 pre_base_after_yaw@244 pre_base_target_written@248 pre_camera_target_written@252 pre_base_finalizer_state@256 pre_base_post_original_pitch@260 pre_base_post_original_yaw@264 pre_apply_count@272 pre_base_apply_count@280 pre_camera_apply_count@288 pre_failure_mask@296 pre_failure_stage@300 pre_failure_count@304 pair_invocation_count@312 pair_mutation_count@320 pair_failure_count@328 pair_failure_mask@332 pair_failure_stage@336 pair_thread_id@340 pair_last_command@344 pair_last_pointer@352 pair_before_pitch@360 pair_before_yaw@364 pair_target_pitch@368 pair_target_yaw@372 pair_after_pitch@376 pair_after_yaw@380 sample_invocations@384 sample_gated@392 sample_fire_enabled@400 sample_dropped@408 sample_sequence@416 sample_thread@420 sample_index@424 sample_count@428 sample_r15_gate@432 sample_snapshot_enabled@436 sample_published_index@440 sample_reserved@444 sample_record@448 sample_entry@456 sample_staging@464 sample_original_rsp@472 staging54@480 staging58@484 sample_a@488 sample_b@492 baseline_a@496 baseline_b@500 target_pitch@504 target_yaw@508 integrity_checks@512 integrity_ok@520 integrity_failures@528 integrity_callsite@536 integrity_relay@544 integrity_observed_call@552(5) integrity_expected_call@557(5) integrity_decoded_relay@568 integrity_expected_relay@576 integrity_observed_relay@584(14) integrity_expected_trampoline@600 integrity_flags@608 integrity_error@612 integrity_stage@616 loop_invocations@640 loop_r15_nonzero@648 loop_dropped@656 loop_sequence@664 loop_index@668 loop_count@672 loop_r15_gate@676 loop_record@680 loop_staging@688 loop_original_rsp@696 loop_entry_rcx@704 loop_snapshot_enabled@712 loop_published_index@716 loop_target_pitch@720 loop_target_yaw@724 size@768\n"
        f"SHARED_STATE_RVA=0x{rva:X}\nSHARED_STATE_MAGIC=0x{MAGIC:08X}\nSHARED_STATE_VERSION={VERSION}\nSHARED_STATE_SIZE={SHARED_SIZE}\nBUILD_ID_HEX={identity_text(identity)}\nDLL_SHA256={digest}\n"
    )


def metadata_text(rva: int, digest: str, identity: bytes, artifact: pathlib.Path) -> tuple[str, str]:
    # Render both generated consumers before moving the PE. Parsing/rendering
    # errors therefore cannot consume a staged artifact or alter a live DLL.
    return aim_hook_with_rva(rva), artifact_text(rva, digest, identity, artifact)


def publish_metadata(aim_text: str, rvas_text: str) -> None:
    write_text_atomic(AIM_HOOK, aim_text)
    write_text_atomic(RVAS, rvas_text)


def pending_status_text(rva: int, digest: str, identity: bytes,
                        live: dict[str, str] | None = None) -> str:
    live = live_header_best_effort() if live is None else live
    lines = [
        "# PENDING_INCOMPATIBLE — not generated deploy metadata. Do not use for injection.",
        "# The live artifact and staged replacement below were independently inspected.",
        "# aim_hook.as is intentionally not claimed to describe either artifact; promote before injecting.",
        "STATUS=PENDING_INCOMPATIBLE",
        f"LIVE_ARTIFACT={DLL.name}",
    ]
    if "version" in live:
        lines.append(f"LIVE_ABI_VERSION={live['version']}")
    if "identity" in live:
        lines.append(f"LIVE_BUILD_ID_HEX={live['identity']}")
    if "digest" in live:
        lines.append(f"LIVE_DLL_SHA256={live['digest']}")
    lines.extend((
        f"PENDING_ARTIFACT={NEXT_DLL.name}",
        f"PENDING_ABI_VERSION={VERSION}",
        f"PENDING_SHARED_STATE_RVA=0x{rva:X}",
        f"PENDING_BUILD_ID_HEX={identity_text(identity)}",
        f"PENDING_DLL_SHA256={digest}",
        "",
    ))
    return "\n".join(lines)


def live_header_best_effort() -> dict[str, str]:
    """Return only facts parsed from the actual live PE; legacy IDs are optional."""
    result: dict[str, str] = {}
    if not DLL.is_file():
        return result
    try:
        result["digest"] = sha256(DLL)
    except OSError:
        return result
    try:
        _, _, version = state_header(DLL)
        result["version"] = str(version)
    except (OSError, RuntimeError, pefile.PEFormatError):
        pass
    try:
        _, identity = build_identity(DLL)
        result["identity"] = identity_text(identity)
    except (OSError, RuntimeError, pefile.PEFormatError):
        pass
    return result


def pending_status_active(content: str | None) -> bool:
    return content is not None and re.search(r"(?m)^STATUS=PENDING_INCOMPATIBLE$", content) is not None


def normal_metadata_matches_live(content: str | None, live: dict[str, str]) -> bool:
    if content is None or pending_status_active(content):
        return False
    return (live.get("version") == str(VERSION)
            and live.get("identity") is not None
            and re.search(rf"(?m)^BUILD_ID_HEX={re.escape(live['identity'])}$", content) is not None
            and re.search(rf"(?m)^DLL_SHA256={re.escape(live.get('digest', ''))}$", content) is not None)


def replace_next_and_publish_pending(source: pathlib.Path, rva: int, digest: str, identity: bytes) -> None:
    """Replace .next and atomically refresh pending metadata for an incompatible live PE."""
    if not source.is_file():
        raise RuntimeError(f"replacement source is missing: {source}")
    previous_status = RVAS.read_text(encoding="utf-8") if RVAS.exists() else None
    live = live_header_best_effort()
    publish_pending = pending_status_active(previous_status) or not normal_metadata_matches_live(previous_status, live)
    candidate = NEXT_DLL.with_name(f".{NEXT_DLL.name}.{os.getpid()}.candidate")
    backup = NEXT_DLL.with_name(f".{NEXT_DLL.name}.{os.getpid()}.rollback")
    had_next = NEXT_DLL.is_file()
    replaced = False
    restored = False
    try:
        if had_next:
            shutil.copyfile(NEXT_DLL, backup)
        shutil.copyfile(source, candidate)
        replace_with_retry(candidate, NEXT_DLL)
        replaced = True
        if publish_pending:
            # Render from the live PE observed before the replacement so status
            # fields cannot accidentally describe the staged artifact as live.
            write_text_atomic(RVAS, pending_status_text(rva, digest, identity, live))
    except BaseException:
        status_error: BaseException | None = None
        if publish_pending:
            try:
                if previous_status is None:
                    RVAS.unlink(missing_ok=True)
                else:
                    write_text_atomic(RVAS, previous_status)
            except BaseException as error:
                status_error = error
        try:
            if replaced:
                if had_next:
                    recovery_copy(backup, NEXT_DLL)
                else:
                    remove_with_retry(NEXT_DLL)
            restored = True
        except BaseException as error:
            if status_error is None:
                status_error = error
        if status_error is not None:
            raise RuntimeError(f"staged replacement/status publication failed; retained backup {backup}: {status_error}")
        raise
    finally:
        candidate.unlink(missing_ok=True)
        if not had_next or not replaced or restored:
            backup.unlink(missing_ok=True)
    backup.unlink(missing_ok=True)


def recovery_copy(source: pathlib.Path, destination: pathlib.Path) -> None:
    candidate = destination.with_name(f".{destination.name}.{os.getpid()}.recovery")
    try:
        shutil.copyfile(source, candidate)
        replace_with_retry(candidate, destination)
    finally:
        candidate.unlink(missing_ok=True)


def promote_and_publish(source: pathlib.Path, rva: int, digest: str, identity: bytes) -> None:
    # The source is never renamed: copy it to a disposable candidate, then use
    # atomic replacements. This supports first install and leaves .next/the
    # freshly-built PE intact if any publication or rollback step fails.
    if not source.is_file():
        raise RuntimeError(f"replacement source is missing: {source}")
    aim_text, rvas_text = metadata_text(rva, digest, identity, DLL)
    previous_dll = DLL.with_name(f".{DLL.name}.{os.getpid()}.rollback")
    candidate = DLL.with_name(f".{DLL.name}.{os.getpid()}.candidate")
    previous_aim = AIM_HOOK.read_text(encoding="utf-8")
    previous_rvas = RVAS.read_text(encoding="utf-8") if RVAS.exists() else None
    had_live = DLL.is_file()
    live_replaced = False
    rollback_restored = False
    try:
        if had_live:
            shutil.copyfile(DLL, previous_dll)
        shutil.copyfile(source, candidate)
        replace_with_retry(candidate, DLL)
        live_replaced = True
        publish_metadata(aim_text, rvas_text)
    except BaseException:
        metadata_error: BaseException | None = None
        try:
            write_text_atomic(AIM_HOOK, previous_aim)
            if previous_rvas is None:
                RVAS.unlink(missing_ok=True)
            else:
                write_text_atomic(RVAS, previous_rvas)
        except BaseException as error:
            metadata_error = error
        try:
            if live_replaced:
                if had_live:
                    # Copy the rollback rather than renaming it, so a failed
                    # destination replacement never destroys the only rollback.
                    recovery_copy(previous_dll, DLL)
                else:
                    remove_with_retry(DLL)
            rollback_restored = True
        except BaseException as error:
            if metadata_error is None:
                metadata_error = error
        if metadata_error is not None:
            recovery_note = (
                f"preserved source {source} and rollback {previous_dll if had_live else '<none>'}"
                if not rollback_restored else f"preserved source {source}; prior live DLL was restored")
            raise RuntimeError(f"publication failed and recovery was incomplete; {recovery_note}: {metadata_error}")
        raise
    finally:
        candidate.unlink(missing_ok=True)
        # A rollback is removed only after either a successful publication or a
        # confirmed successful restore. Keep it for manual recovery otherwise.
        if not had_live or not live_replaced or rollback_restored:
            previous_dll.unlink(missing_ok=True)
    previous_dll.unlink(missing_ok=True)


def promote() -> int:
    if not NEXT_DLL.is_file():
        print(f"ERROR: no staged replacement exists: {NEXT_DLL}")
        return 2
    rva, digest, identity = validate_abi(NEXT_DLL)
    try:
        # The staged source remains intact until both the live PE and its
        # matching metadata have been published successfully.
        promote_and_publish(NEXT_DLL, rva, digest, identity)
    except PermissionError:
        print("ERROR: bluelock_native.dll or generated metadata is locked; exit Deadlock before --promote")
        return 3
    try:
        remove_with_retry(NEXT_DLL)
    except PermissionError:
        print(f"ERROR: promotion succeeded but {NEXT_DLL.name} cleanup is locked; live DLL and metadata are published consistently, and the staged copy was retained")
        return 4
    print(f"promoted {DLL} (ABI v{VERSION}, RVA 0x{rva:X}, build ID {identity_text(identity)}, SHA-256 {digest})")
    return 0


def validate_source_contract() -> None:
    """Reject the known ABI-v10 assembly/diagnostic regressions before build."""
    assembly = SAMPLE_SOURCE.read_text(encoding="utf-8")
    native = SOURCE.read_text(encoding="utf-8")
    required_assembly = (
        "mov eax, dword ptr [r10+LOOP_SEQUENCE]",
        "lock cmpxchg dword ptr [r10+LOOP_SEQUENCE], ecx",
        ".writer_admission_failed:",
        "lock inc qword ptr [r10+LOOP_DROPPED]",
        "mov edx, r9d\n    imul edx, edx, 12",
        "mov dword ptr [r10+LOOP_PUBLISHED_INDEX], r9d",
        "mov eax, dword ptr [r10+PUBLISHED_GENERATION]",
        "mfence",
        "mov r11d, 3",
        "Snapshot coherence failures intentionally do not reach this counter.",
    )
    for text in required_assembly:
        if text not in assembly:
            raise RuntimeError(f"ABI v10 assembly contract missing: {text!r}")
    if "lea r8, [r10+16+r9]" in assembly:
        raise RuntimeError("ABI v10 assembly stores the published index as a byte offset")
    required_native = (
        "std::memcpy(&observed_rel32, observed_call + 1, sizeof(observed_rel32))",
        "decoded_relay_address == reinterpret_cast<uintptr_t>(g_relay)",
        "std::memcmp(observed_relay, expected_relay, kRelaySize) == 0",
    )
    for text in required_native:
        if text not in native:
            raise RuntimeError(f"ABI v10 integrity contract missing: {text!r}")


def build(stage_only: bool = False) -> int:
    validate_source_contract()
    if not ZIG.is_file():
        raise SystemExit(f"Zig toolchain missing: {ZIG}")
    STAGING_DLL.unlink(missing_ok=True)
    identity = secrets.token_bytes(IDENTITY_SIZE)
    # The fallback ID is only for deliberate ad-hoc compiles; a managed build
    # must generate a unique non-default 128-bit image identity.
    if identity == DEFAULT_BUILD_ID:
        raise RuntimeError("random build identity unexpectedly matched the ad-hoc default")
    lo = int.from_bytes(identity[:8], "little")
    hi = int.from_bytes(identity[8:], "little")
    cmd = [str(ZIG), "c++", "-target", "x86_64-windows-gnu", "-std=c++17", "-O3", "-shared",
           f"-DBLUELOCK_BUILD_ID_LO=0x{lo:016X}ULL", f"-DBLUELOCK_BUILD_ID_HI=0x{hi:016X}ULL",
           str(SOURCE), str(SAMPLE_SOURCE), "-o", str(STAGING_DLL), "-lkernel32"]
    print("+", subprocess.list2cmdline(cmd))
    subprocess.run(cmd, check=True)
    rva, digest, built_identity = validate_abi(STAGING_DLL)
    if built_identity != identity:
        raise RuntimeError("built PE identity export does not match the compiler-supplied build identity")
    if stage_only:
        try:
            replace_next_and_publish_pending(STAGING_DLL, rva, digest, identity)
            # Validate the materialized destination, rather than assuming the
            # copied compiler output survived publication and later cleanup.
            staged_rva, staged_digest, staged_identity = validate_abi(NEXT_DLL, expected_hash=digest)
            if (staged_rva, staged_identity) != (rva, identity):
                raise RuntimeError(f"published {NEXT_DLL} does not match the validated build")
        except PermissionError:
            raise RuntimeError(f"{NEXT_DLL.name} or pending status is locked; v{VERSION} remains at {STAGING_DLL}. Close locking tools and rerun build")
        print(f"staged ABI v{VERSION} replacement at {NEXT_DLL}; normal live metadata was not modified")
        print(f"built {NEXT_DLL}\nshared-state RVA: 0x{rva:X}\nbuild ID: {identity_text(identity)}\nSHA-256: {digest}")
        return 0
    else:
        # Remove a stale staged artifact *before* touching the live DLL. If a
        # locked .next cannot be removed, abort with the live PE and generated
        # metadata unchanged instead of replacing live then failing cleanup.
        try:
            remove_with_retry(NEXT_DLL)
        except PermissionError:
            raise RuntimeError(f"{NEXT_DLL.name} is locked; live DLL and generated metadata were left unchanged")
        try:
            promote_and_publish(STAGING_DLL, rva, digest, identity)
            output = DLL
            print("replaced live DLL and atomically published its metadata after removing any stale next DLL")
        except PermissionError:
            try:
                replace_next_and_publish_pending(STAGING_DLL, rva, digest, identity)
            except PermissionError:
                raise RuntimeError(f"live DLL, {NEXT_DLL.name}, or pending status is locked; v{VERSION} remains at {STAGING_DLL}. Close locking tools and rerun build")
            print(f"live DLL is locked; staged ABI v{VERSION} replacement at {NEXT_DLL}; normal generated metadata still describes live {DLL.name}")
            print(f"built {NEXT_DLL}\nshared-state RVA: 0x{rva:X}\nbuild ID: {identity_text(identity)}\nSHA-256: {digest}")
            return 0
    # Metadata only ever describes the live DLL that inject.py consumes. A
    # staged .next is deliberately metadata-free until --promote succeeds.
    print(f"built {DLL}\nshared-state RVA: 0x{rva:X}\nbuild ID: {identity_text(identity)}\nSHA-256: {digest}")
    return 0


class PromotionTransactionTests(unittest.TestCase):
    def test_source_contract(self) -> None:
        validate_source_contract()

    def setUp(self) -> None:
        self.temp = tempfile.TemporaryDirectory()
        self.root = pathlib.Path(self.temp.name)
        self.old = (DLL, NEXT_DLL, RVAS, AIM_HOOK)
        globals()["DLL"] = self.root / "bluelock_native.dll"
        globals()["NEXT_DLL"] = self.root / "bluelock_native.next.dll"
        globals()["RVAS"] = self.root / "generated_rvas.txt"
        globals()["AIM_HOOK"] = self.root / "aim_hook.as"
        AIM_HOOK.write_text("const uint64 SHARED_STATE_RVA = 0;\n", encoding="utf-8")

    def tearDown(self) -> None:
        globals()["DLL"], globals()["NEXT_DLL"], globals()["RVAS"], globals()["AIM_HOOK"] = self.old
        self.temp.cleanup()

    def test_missing_live_install_preserves_source(self) -> None:
        source = self.root / "new.dll"; source.write_bytes(b"new")
        promote_and_publish(source, 0x52000, "abc", bytes(range(16)))
        self.assertEqual(DLL.read_bytes(), b"new")
        self.assertEqual(source.read_bytes(), b"new")
        self.assertIn("BUILD_ID_HEX=000102030405060708090a0b0c0d0e0f", RVAS.read_text(encoding="utf-8"))
        self.assertIn("DLL_SHA256=abc", RVAS.read_text(encoding="utf-8"))

    def test_metadata_failure_preserves_staged_source(self) -> None:
        source = self.root / "new.dll"; source.write_bytes(b"new")
        with mock.patch(__name__ + ".publish_metadata", side_effect=PermissionError("metadata lock")):
            with self.assertRaises(PermissionError):
                promote_and_publish(source, 0x52000, "abc", bytes(range(16)))
        self.assertTrue(source.exists())
        self.assertFalse(DLL.exists())

    def test_locked_rollback_destination_keeps_backup(self) -> None:
        DLL.write_bytes(b"old")
        source = self.root / "new.dll"; source.write_bytes(b"new")
        with mock.patch(__name__ + ".publish_metadata", side_effect=PermissionError("metadata lock")), \
             mock.patch(__name__ + ".recovery_copy", side_effect=PermissionError("live DLL locked")):
            with self.assertRaises(RuntimeError):
                promote_and_publish(source, 0x52000, "abc", bytes(range(16)))
        backups = list(self.root.glob(".bluelock_native.dll.*.rollback"))
        self.assertEqual(len(backups), 1)
        self.assertEqual(backups[0].read_bytes(), b"old")
        self.assertEqual(source.read_bytes(), b"new")

    def test_restaging_refreshes_pending_identity(self) -> None:
        DLL.write_bytes(b"legacy-live")
        NEXT_DLL.write_bytes(b"old-next")
        old_status = "STATUS=PENDING_INCOMPATIBLE\nPENDING_BUILD_ID_HEX=old\n"
        RVAS.write_text(old_status, encoding="utf-8")
        source = self.root / "new.dll"; source.write_bytes(b"new-next")
        with mock.patch(__name__ + ".live_header_best_effort", return_value={"digest": "live", "version": "2"}):
            replace_next_and_publish_pending(source, 0x53000, "newhash", bytes(range(16)))
        status = RVAS.read_text(encoding="utf-8")
        self.assertEqual(NEXT_DLL.read_bytes(), b"new-next")
        self.assertIn("PENDING_SHARED_STATE_RVA=0x53000", status)
        self.assertIn("PENDING_BUILD_ID_HEX=000102030405060708090a0b0c0d0e0f", status)
        self.assertIn("PENDING_DLL_SHA256=newhash", status)
        self.assertIn("LIVE_DLL_SHA256=live", status)

    def test_pending_publication_failure_restores_next_and_status(self) -> None:
        NEXT_DLL.write_bytes(b"old-next")
        old_status = "STATUS=PENDING_INCOMPATIBLE\nPENDING_BUILD_ID_HEX=old\n"
        RVAS.write_text(old_status, encoding="utf-8")
        source = self.root / "new.dll"; source.write_bytes(b"new-next")
        original_write = write_text_atomic
        failed = False

        def fail_pending_once(path: pathlib.Path, content: str) -> None:
            nonlocal failed
            if path == RVAS and not failed:
                failed = True
                raise PermissionError("status lock")
            original_write(path, content)

        with mock.patch(__name__ + ".live_header_best_effort", return_value={"digest": "live", "version": "2"}), \
             mock.patch(__name__ + ".write_text_atomic", side_effect=fail_pending_once):
            with self.assertRaises(PermissionError):
                replace_next_and_publish_pending(source, 0x53000, "newhash", bytes(range(16)))
        self.assertEqual(NEXT_DLL.read_bytes(), b"old-next")
        self.assertEqual(RVAS.read_text(encoding="utf-8"), old_status)

    def test_cleanup_failure_keeps_successful_promotion(self) -> None:
        NEXT_DLL.write_bytes(b"new")
        with mock.patch(__name__ + ".validate_abi", return_value=(0x52000, "abc", bytes(range(16)))), \
             mock.patch(__name__ + ".remove_with_retry", side_effect=PermissionError("next locked")):
            self.assertEqual(promote(), 4)
        self.assertEqual(DLL.read_bytes(), b"new")
        self.assertTrue(NEXT_DLL.exists())
        self.assertIn("DLL_SHA256=abc", RVAS.read_text(encoding="utf-8"))


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--promote", action="store_true", help="replace an unlocked DLL with validated bluelock_native.next.dll")
    parser.add_argument("--stage", action="store_true", help="build only bluelock_native.next.dll; never modify the live DLL")
    parser.add_argument("--self-test", action="store_true", help="run focused promotion transaction fault-injection tests")
    args = parser.parse_args()
    if sum((args.promote, args.stage, args.self_test)) > 1:
        parser.error("--promote, --stage, and --self-test are mutually exclusive")
    if args.self_test:
        return 0 if unittest.main(argv=[sys.argv[0]], exit=False).result.wasSuccessful() else 1
    return promote() if args.promote else build(args.stage)


if __name__ == "__main__":
    raise SystemExit(main())
