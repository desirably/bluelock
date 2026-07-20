# bluelock native companion

ABI v10 is a staged-only, observation-only broad loop-body probe. The previous v9 hook at client RVA `0x1613D73` was persistent and integrity-valid, but static disassembly showed it was post-gated by `test r15b,r15b; je 0x1613DBF`; zero invocations therefore did not establish that the loop was unreachable. ABI v10 instead patches client RVA `0x1613C88`, an inside-loop branch target after the optional `0x1613C83` call. The exact displaced bytes are `48 8B 74 24 30` (`mov rsi,[rsp+0x30]`), and execution resumes at `0x1613C8D`.

The patch remains an exact five-byte `E9` detour to a near relay. The relay remains an exact 14-byte `FF 25 00 00 00 00` plus the eight-byte trampoline target. Installation still verifies exact original bytes, suspends peers while patching, restores the callsite only when the installed E9 matches, and retains relay/resume storage for the process lifetime. No promotion, injection, or automatic mutation is performed.

ABI v10 preserves the complete v9 shared-state prefix through offset 639 and extends the state to 768 bytes. The v9 sample fields at 384–511 are historical/stagnant and are not active semantics. The v10 loop fields are:

```text
loop_invocations@640 loop_r15_nonzero@648 loop_dropped@656
loop_sequence@664 loop_index@668 loop_count@672 loop_r15_gate@676
loop_record@680 loop_staging@688 loop_original_rsp@696 loop_entry_rcx@704
loop_snapshot_enabled@712 loop_published_index@716
loop_target_pitch@720 loop_target_yaw@724 reserve@728..767
```

The assembly is a simple leaf probe. It saves flags before atomics, preserves volatile GPRs RAX/RCX/RDX/R8–R11, XMM0–XMM5, and original RSP, then replays the displaced native instruction after restoring state. It increments loop invocations on every entry and records whether original `r15b` was nonzero. A single nonblocking CAS may publish minimal register context under an odd/even `loop_sequence`; admission contention and sequence-busy/CAS-fail paths increment `loop_dropped` exactly once, releasing the private writer when acquired. It never calls, allocates, blocks, spins, throws, or dereferences `rdi`/`r13`; `loop_count` is intentionally zero. The optional snapshot fields read only the already-published local shared snapshot and do not mutate it.

Integrity sampling now validates the C88 E9 callsite, its decoded relay address, the relay's 14 bytes and embedded trampoline target, and the resume pointer. `integrity_decoded_relay` is the address decoded from the callsite E9; it is explicitly **not** the trampoline address. The expected relay bytes are constructed from the expected trampoline, not reread from the relay. Integrity is diagnostic only and carries no shot authority.

The probe does not alter commands, sources, angles, snapshots, or game state and makes no claim that loop reachability or telemetry is shot authority.

## Stage only

```bat
py safefirstlock\native\build.py --stage
py safefirstlock\native\build.py --self-test
py safefirstlock\native\inject.py --self-test
```

`--stage` writes only `bluelock_native.next.dll` and truthful pending metadata when required. It never promotes or injects. Do not `--promote`, inject, or `FreeLibrary` this process-lifetime DLL.
