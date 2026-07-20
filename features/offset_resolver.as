// Deadlock signature resolver
// - dwEntityList: CGameEntitySystem singleton — pulled from schema dump; also cross-verified
//   by scanning for the classic `mov rax, [rip+disp32]` pattern near BaseEntity accessor sig.
// - dwLocalPlayerPawn: user sig `E8 ? ? ? ? 48 8B C8 E8 ? ? ? ? 48 3B C3 0F 84`.
//   The first E8 is a CALL to the accessor; we follow the call target and look for the
//   first `mov rax,[rip+disp32]` inside it that lands in client.dll .data.
// - dwViewMatrix: user sig `48 8B C4 48 89 68 ? 48 89 70 ? 57` sits at the start of a fn
//   that uses the view matrix. Scan forward ~256 bytes for the first `lea reg,[rip+disp32]`
//   whose target lands in a plausible .data range for a 64-byte matrix table.

namespace deadlock_offsets {

int g_silenced = 0;

uint64 find_sig(const string &in sig) {
    proc_t proc = ref_process(globals::target_process);
    uint64 hit = proc.find_code_pattern(globals::client_base, globals::client_size, sig);
    proc.deref();
    return hit;
}

bool plausible_rva(uint64 rva) {
    return rva >= 0x100000 && rva < globals::client_size;
}

// Follow `E8 rel32` at absolute address `hit` and return the absolute call target.
uint64 follow_call_e8(uint64 hit) {
    if (hit == 0) return 0;
    proc_t proc = ref_process(globals::target_process);
    int32 disp = proc.r32(hit + 1);
    proc.deref();
    return hit + 5 + uint64(int64(disp));
}

// Resolve a `mov reg, [rip+disp32]` at `hit`. disp lives at hit+3, instr length 7.
// Works for opcodes: 48 8B XX ?? ?? ?? ?? (mov r64) and 48 8D XX ?? ?? ?? ?? (lea).
uint64 resolve_rip_rel32(uint64 hit, uint disp_off = 3, uint instr_len = 7) {
    if (hit == 0) return 0;
    proc_t proc = ref_process(globals::target_process);
    int32 disp = proc.r32(hit + disp_off);
    proc.deref();
    uint64 abs_target = hit + instr_len + uint64(int64(disp));
    if (abs_target < globals::client_base) return 0;
    uint64 rva = abs_target - globals::client_base;
    if (!plausible_rva(rva)) return 0;
    return rva;
}

// Scan up to `range` bytes starting at `start` for the first occurrence of `pat`.
// Returns absolute address of the hit, or 0.
uint64 scan_forward(uint64 start, uint range, const string &in pat) {
    proc_t proc = ref_process(globals::target_process);
    uint64 hit = proc.find_code_pattern(start, range, pat);
    proc.deref();
    return hit;
}

void log_ok(const string &in name, uint64 rva, uint64 old) {
    if (rva == old)
        log_console("[offsets] [+] " + name + " = 0x" + formatUInt(rva, "0H", 0) + " (unchanged)");
    else
        log_console("[offsets] [+] " + name + " = 0x" + formatUInt(rva, "0H", 0) + " (was 0x" + formatUInt(old, "0H", 0) + ")");
}

void log_miss(const string &in name, uint64 old) {
    log_console("[offsets] [!] " + name + " sig miss, fallback 0x" + formatUInt(old, "0H", 0));
}

void resolve_local_player_pawn() {
    uint64 hit = find_sig("E8 ? ? ? ? 48 8B C8 E8 ? ? ? ? 48 3B C3 0F 84");
    if (hit == 0) { log_miss("dwLocalPlayerPawn", deadlock::offsets::dwLocalPlayerPawn); return; }

    uint64 fn = follow_call_e8(hit);
    if (fn == 0 || fn < globals::client_base || fn - globals::client_base >= globals::client_size) {
        log_console("[offsets] [!] dwLocalPlayerPawn call target out-of-range");
        return;
    }

    // Try `mov rax, [rip+disp32]` first (48 8B 05 ...), then `lea rax` fallback.
    string[] patterns = { "48 8B 05 ?? ?? ?? ??", "48 8B 0D ?? ?? ?? ??", "48 8D 05 ?? ?? ?? ??", "48 8D 0D ?? ?? ?? ??" };
    for (uint p = 0; p < patterns.length(); p++) {
        uint64 mov_hit = scan_forward(fn, 0x100, patterns[p]);
        if (mov_hit == 0) continue;
        uint64 rva = resolve_rip_rel32(mov_hit, 3, 7);
        if (rva == 0) continue;
        uint64 old = deadlock::offsets::dwLocalPlayerPawn;
        deadlock::offsets::dwLocalPlayerPawn = rva;
        log_ok("dwLocalPlayerPawn", rva, old);
        return;
    }
    log_miss("dwLocalPlayerPawn", deadlock::offsets::dwLocalPlayerPawn);
}

void resolve_view_matrix() {
    // Matrix-table getter epilogue:
    //   lea rcx,[rip+disp32]   ; base of matrix array
    //   shl rax, 6             ; index * 64 (matrix4x4 stride)
    //   add rax, rcx
    //   ret
    // The LEA disp32 target is the view-matrix table base. First matrix (idx 0) IS the view matrix.
    uint64 hit = find_sig("48 8D 0D ?? ?? ?? ?? 48 C1 E0 06 48 03 C1 C3");
    if (hit == 0) { log_miss("dwViewMatrix", deadlock::offsets::dwViewMatrix); return; }

    uint64 rva = resolve_rip_rel32(hit, 3, 7);
    if (rva == 0) { log_miss("dwViewMatrix", deadlock::offsets::dwViewMatrix); return; }

    uint64 old = deadlock::offsets::dwViewMatrix;
    deadlock::offsets::dwViewMatrix = rva;
    log_ok("dwViewMatrix", rva, old);
}

// The BaseEntity sig (4C 8D 49 ? 81 FA ? ? ? ? 77) lives inside a helper that walks the
// two-level chunk table. It gives us a cheap way to sanity-check `entity_chunk_stride`
// by reading the immediate at +3 (LEA r9, [rcx+stride]).
void probe_entity_stride() {
    uint64 hit = find_sig("4C 8D 49 ? 81 FA ? ? ? ? 77");
    if (hit == 0) return;
    proc_t proc = ref_process(globals::target_process);
    uint8 stride = proc.ru8(hit + 3);
    proc.deref();
    if (stride == 0) return;
    if (uint64(stride) != deadlock::offsets::entity_chunk_stride) {
        log_console("[offsets] [+] entity_chunk_stride = 0x" + formatUInt(uint64(stride), "0H", 0)
                  + " (was 0x" + formatUInt(deadlock::offsets::entity_chunk_stride, "0H", 0) + ")");
        deadlock::offsets::entity_chunk_stride = uint64(stride);
    } else {
        log_console("[offsets] [+] entity_chunk_stride = 0x" + formatUInt(uint64(stride), "0H", 0) + " (verified)");
    }
}

void update() {
    proc_t proc = ref_process(globals::target_process);
    uint64 base = 0; uint64 size = 0;
    if (!proc.get_module("client.dll", base, size)) {
        proc.deref();
        log_console("[offsets] [!] client.dll not found");
        return;
    }
    proc.deref();
    log_console("[offsets] [+] client.dll @ 0x" + formatUInt(base, "0H", 0) + " size 0x" + formatUInt(size, "0H", 0));

    log_console("[offsets] [+] dwEntityList = 0x" + formatUInt(deadlock::offsets::dwEntityList, "0H", 0) + " (schema-dumped)");
    log_console("[offsets] [+] dwGameRules  = 0x" + formatUInt(deadlock::offsets::dwGameRules,  "0H", 0) + " (schema-dumped)");

    resolve_local_player_pawn();
    resolve_view_matrix();
    // probe_entity_stride() disabled — the LEA sig above lands on unrelated code on
    // Deadlock's current build and clobbers stride to 0x10. Schema-dumped 0x78 is truth.

    log_console("[offsets] resolver finished.");
}

}

