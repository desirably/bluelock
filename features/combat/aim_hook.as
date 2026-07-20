namespace deadlock_aim_hook {

const uint64 SHARED_STATE_RVA = 0x53000;
const uint SHARED_MAGIC = 0x4B4C5542;
const uint SHARED_VERSION = 10;
const uint64 SHARED_SIZE = 768;
const uint64 SHARED_PUBLISHED_INDEX = 8;
const uint64 SHARED_PUBLISHED_GENERATION = 12;
const uint64 SHARED_SLOT_0 = 16;
const uint64 SHARED_SLOT_1 = 28;
const uint64 SHARED_STATUS = 40;
const uint64 SHARED_ERROR = 44;
const uint64 SHARED_TELEMETRY_SEQUENCE = 48;
const uint64 SHARED_FAILURE_COUNT = 52;
const uint64 SHARED_APPLY_COUNT = 56;
const uint64 SHARED_BASE_APPLY_COUNT = 64;
const uint64 SHARED_CAMERA_APPLY_COUNT = 72;
const uint64 SHARED_LAST_CMD = 80;
const uint64 SHARED_LAST_BASE_ANGLE = 88;
const uint64 SHARED_LAST_CAMERA_ANGLE = 96;
const uint64 SHARED_LAST_BASE_BEFORE_PITCH = 104;
const uint64 SHARED_LAST_BASE_BEFORE_YAW = 108;
const uint64 SHARED_LAST_BASE_AFTER_PITCH = 112;
const uint64 SHARED_LAST_BASE_AFTER_YAW = 116;
const uint64 SHARED_LAST_CAMERA_BEFORE_PITCH = 120;
const uint64 SHARED_LAST_CAMERA_BEFORE_YAW = 124;
const uint64 SHARED_LAST_CAMERA_AFTER_PITCH = 128;
const uint64 SHARED_LAST_CAMERA_AFTER_YAW = 132;
const uint64 SHARED_FAILURE_MASK = 136;
const uint64 SHARED_FAILURE_STAGE = 140;
const uint64 SHARED_HISTORY_COUNT = 144;
const uint64 SHARED_HISTORY_VALID_ENTRIES = 148;
const uint64 SHARED_HISTORY_UPDATED_ENTRIES = 152;
const uint64 SHARED_HISTORY_FAILURE_COUNT = 156;
const uint64 SHARED_LAST_HISTORY_ENTRY = 160;
const uint64 SHARED_LAST_HISTORY_BEFORE_PITCH_DELTA = 168;
const uint64 SHARED_LAST_HISTORY_BEFORE_YAW_DELTA = 172;
const uint64 SHARED_LAST_HISTORY_AFTER_PITCH_DELTA = 176;
const uint64 SHARED_LAST_HISTORY_AFTER_YAW_DELTA = 180;
const uint64 SHARED_PRE_HISTORY_OWNER = 184;
const uint64 SHARED_PRE_HISTORY_VECTOR = 192;
const uint64 SHARED_PRE_HISTORY_COUNT = 200;
const uint64 SHARED_PRE_HISTORY_VALID_ENTRIES = 204;
const uint64 SHARED_PRE_HISTORY_UPDATED_ENTRIES = 208;
const uint64 SHARED_PRE_HISTORY_FAILURE_COUNT = 212;
const uint64 SHARED_PRE_LAST_HISTORY_ENTRY = 216;
const uint64 SHARED_PRE_HISTORY_BEFORE_PITCH_DELTA = 224;
const uint64 SHARED_PRE_HISTORY_BEFORE_YAW_DELTA = 228;
const uint64 SHARED_PRE_HISTORY_AFTER_PITCH_DELTA = 232;
const uint64 SHARED_PRE_HISTORY_AFTER_YAW_DELTA = 236;
const uint64 SHARED_PRE_BASE_AFTER_PITCH = 240;
const uint64 SHARED_PRE_BASE_AFTER_YAW = 244;
const uint64 SHARED_PRE_BASE_TARGET_WRITTEN = 248;
const uint64 SHARED_PRE_CAMERA_TARGET_WRITTEN = 252;
const uint64 SHARED_PRE_BASE_FINALIZER_STATE = 256;
const uint64 SHARED_PRE_BASE_POST_ORIGINAL_PITCH = 260;
const uint64 SHARED_PRE_BASE_POST_ORIGINAL_YAW = 264;
const uint64 SHARED_PRE_APPLY_COUNT = 272;
const uint64 SHARED_PRE_BASE_APPLY_COUNT = 280;
const uint64 SHARED_PRE_CAMERA_APPLY_COUNT = 288;
const uint64 SHARED_PRE_FAILURE_MASK = 296;
const uint64 SHARED_PRE_FAILURE_STAGE = 300;
const uint64 SHARED_PRE_FAILURE_COUNT = 304;
// ABI v7 callsite-pair telemetry. The v6 fields above are retained as
// compatibility/previous-experiment fields and no longer advance in this hook.
const uint64 SHARED_PAIR_INVOCATION_COUNT = 312;
const uint64 SHARED_PAIR_MUTATION_COUNT = 320;
const uint64 SHARED_PAIR_FAILURE_COUNT = 328;
const uint64 SHARED_PAIR_FAILURE_MASK = 332;
const uint64 SHARED_PAIR_FAILURE_STAGE = 336;
const uint64 SHARED_PAIR_THREAD_ID = 340;
const uint64 SHARED_PAIR_LAST_COMMAND = 344;
const uint64 SHARED_PAIR_LAST_POINTER = 352;
const uint64 SHARED_PAIR_BEFORE_PITCH = 360;
const uint64 SHARED_PAIR_BEFORE_YAW = 364;
const uint64 SHARED_PAIR_TARGET_PITCH = 368;
const uint64 SHARED_PAIR_TARGET_YAW = 372;
const uint64 SHARED_PAIR_AFTER_PITCH = 376;
const uint64 SHARED_PAIR_AFTER_YAW = 380;
const uint64 SHARED_SAMPLE_INVOCATIONS = 384;
const uint64 SHARED_SAMPLE_GATED = 392;
const uint64 SHARED_SAMPLE_FIRE_ENABLED = 400;
const uint64 SHARED_SAMPLE_DROPPED = 408;
const uint64 SHARED_SAMPLE_SEQUENCE = 416;
const uint64 SHARED_SAMPLE_THREAD = 420;
const uint64 SHARED_SAMPLE_INDEX = 424;
const uint64 SHARED_SAMPLE_COUNT = 428;
const uint64 SHARED_SAMPLE_R15_GATE = 432;
const uint64 SHARED_SAMPLE_SNAPSHOT_ENABLED = 436;
const uint64 SHARED_SAMPLE_PUBLISHED_INDEX = 440;
const uint64 SHARED_SAMPLE_RECORD = 448;
const uint64 SHARED_SAMPLE_ENTRY = 456;
const uint64 SHARED_SAMPLE_STAGING = 464;
const uint64 SHARED_SAMPLE_ORIGINAL_RSP = 472;
const uint64 SHARED_STAGING54 = 480;
const uint64 SHARED_STAGING58 = 484;
const uint64 SHARED_SAMPLE_A = 488;
const uint64 SHARED_SAMPLE_B = 492;
const uint64 SHARED_BASELINE_A = 496;
const uint64 SHARED_BASELINE_B = 500;
const uint64 SHARED_TARGET_PITCH = 504;
const uint64 SHARED_TARGET_YAW = 508;
const uint64 SHARED_INTEGRITY_CHECKS = 512;
const uint64 SHARED_INTEGRITY_OK = 520;
const uint64 SHARED_INTEGRITY_FAILURES = 528;
const uint64 SHARED_INTEGRITY_CALLSITE = 536;
const uint64 SHARED_INTEGRITY_RELAY = 544;
const uint64 SHARED_INTEGRITY_OBSERVED_CALL = 552;
const uint64 SHARED_INTEGRITY_EXPECTED_CALL = 557;
const uint64 SHARED_INTEGRITY_DECODED_RELAY = 568;
const uint64 SHARED_INTEGRITY_EXPECTED_RELAY = 576;
const uint64 SHARED_INTEGRITY_OBSERVED_RELAY = 584;
const uint64 SHARED_INTEGRITY_EXPECTED_TRAMPOLINE = 600;
const uint64 SHARED_INTEGRITY_FLAGS = 608;
const uint64 SHARED_INTEGRITY_ERROR = 612;
const uint64 SHARED_INTEGRITY_STAGE = 616;
// ABI v10 loop telemetry. The v9 sample_* fields above are historical/inactive;
// the live loop diagnostics below are published by the current native ABI.
const uint64 SHARED_LOOP_INVOCATIONS = 640;
const uint64 SHARED_LOOP_R15_NONZERO = 648;
const uint64 SHARED_LOOP_DROPPED = 656;
const uint64 SHARED_LOOP_SEQUENCE = 664;
const uint64 SHARED_LOOP_INDEX = 668;
const uint64 SHARED_LOOP_COUNT = 672;
const uint64 SHARED_LOOP_R15_GATE = 676;
const uint64 SHARED_LOOP_RECORD = 680;
const uint64 SHARED_LOOP_STAGING = 688;
const uint64 SHARED_LOOP_ORIGINAL_RSP = 696;
const uint64 SHARED_LOOP_ENTRY_RCX = 704;
const uint64 SHARED_LOOP_SNAPSHOT_ENABLED = 712;
const uint64 SHARED_LOOP_PUBLISHED_INDEX = 716;
const uint64 SHARED_LOOP_TARGET_PITCH = 720;
const uint64 SHARED_LOOP_TARGET_YAW = 724;

const int NATIVE_ABSENT = 0;
const int NATIVE_COMPATIBLE = 1;
const int NATIVE_INCOMPATIBLE = 2;

uint64 g_module_base = 0;
uint64 g_state = 0;
uint64 g_last_debug_ms = 0;
bool g_incompatible_logged = false;

bool target_range(uint64 address, uint64 size) {
    if (address == 0 || size == 0) return false;
    uint64 end = address + size - 1;
    return end >= address && globals::process.proc.is_valid_address(address) && globals::process.proc.is_valid_address(end);
}

string format_remote_bytes(uint64 address, uint count) {
    if (!target_range(address, count)) return "unavailable";
    string result = "";
    for (uint i = 0; i < count; i++) {
        result += formatUInt(uint64(globals::process.proc.ru8(address + i)), "0H", 2);
    }
    return result;
}

string format_expected_relay_bytes(uint64 trampoline) {
    string result = "";
    result += formatUInt(uint64(0xFF), "0H", 2);
    result += formatUInt(uint64(0x25), "0H", 2);
    for (uint i = 0; i < 6; i++) {
        result += formatUInt(uint64(0), "0H", 2);
    }
    for (uint i = 0; i < 8; i++) {
        result += formatUInt((trampoline >> (i * 8)) & 0xFF, "0H", 2);
    }
    return result;
}

void disable_incompatible_slots(uint64 state) {
    // Slots/index are the v2+ stable prefix. Disable both before publishing an
    // index so an old installed wrapper cannot retain a stale active snapshot.
    globals::process.proc.wu32(state + SHARED_SLOT_0, 0);
    globals::process.proc.wu32(state + SHARED_SLOT_1, 0);
    uint current = globals::process.proc.ru32(state + SHARED_PUBLISHED_INDEX);
    if (current > 1) current = 0;
    globals::process.proc.wu32(state + SHARED_PUBLISHED_GENERATION,
        globals::process.proc.ru32(state + SHARED_PUBLISHED_GENERATION) + 1);
    globals::process.proc.wu32(state + SHARED_PUBLISHED_INDEX, current);
}

int availability() {
    if (!process::is_alive(globals::process.proc)) return NATIVE_ABSENT;
    uint64 module_size = 0;
    uint64 base = 0;
    if (!globals::process.proc.get_module("bluelock_native.dll", base, module_size) || base == 0 || SHARED_STATE_RVA == 0) {
        g_module_base = 0;
        g_state = 0;
        return NATIVE_ABSENT;
    }
    uint64 state = base + SHARED_STATE_RVA;
    // The first 40 bytes are stable v2+ state and enough to safely quiesce an
    // incompatible loaded hook. Do not assume its larger ABI-specific layout exists.
    if (state < base || !target_range(state, 40) || globals::process.proc.ru32(state) != SHARED_MAGIC) return NATIVE_ABSENT;
    uint version = globals::process.proc.ru32(state + 4);
    if (version != SHARED_VERSION) {
        disable_incompatible_slots(state);
        g_module_base = base;
        g_state = 0;
        if (!g_incompatible_logged) {
            log("[hook] incompatible native ABI v" + version + " loaded; snapshots disabled, restart Deadlock after promoting v10");
            g_incompatible_logged = true;
        }
        return NATIVE_INCOMPATIBLE;
    }
    if (!target_range(state, SHARED_SIZE)) return NATIVE_ABSENT;
    g_module_base = base;
    g_state = state;
    return NATIVE_COMPATIBLE;
}

bool locate_shared() { return availability() == NATIVE_COMPATIBLE; }

bool install() {
    int state = availability();
    if (state == NATIVE_COMPATIBLE) log("[hook] native companion shared state v10 loop/integrity diagnostics found");
    else if (state == NATIVE_ABSENT) log("[hook] native companion absent; external silent writer remains fallback");
    return true;
}

bool is_installed() {
    return availability() == NATIVE_COMPATIBLE && globals::process.proc.r32(g_state + SHARED_STATUS) == 1;
}

bool suppresses_fallback() { return availability() == NATIVE_INCOMPATIBLE; }

void write_shared(bool active, float pitch, float yaw) {
    if (availability() != NATIVE_COMPATIBLE) return;
    uint current = globals::process.proc.ru32(g_state + SHARED_PUBLISHED_INDEX);
    if (current > 1) current = 0;
    uint inactive = current ^ 1;
    array<uint8> payload(12);
    uint enabled = active ? 1 : 0;
    uint pitch_bits = float_to_bits(pitch);
    uint yaw_bits = float_to_bits(yaw);
    for (uint i = 0; i < 4; i++) {
        payload[i] = uint8((enabled >> (i * 8)) & 0xFF);
        payload[4 + i] = uint8((pitch_bits >> (i * 8)) & 0xFF);
        payload[8 + i] = uint8((yaw_bits >> (i * 8)) & 0xFF);
    }
    uint64 slot = g_state + (inactive == 0 ? SHARED_SLOT_0 : SHARED_SLOT_1);
    if (!globals::process.proc.wvm(slot, payload)) return;
    uint next_generation = globals::process.proc.ru32(g_state + SHARED_PUBLISHED_GENERATION) + 1;
    globals::process.proc.wu32(g_state + SHARED_PUBLISHED_GENERATION, next_generation);
    globals::process.proc.wu32(g_state + SHARED_PUBLISHED_INDEX, inactive);
}

void debug_status() {
    // A compatible shared block is diagnostically useful even while the
    // native companion reports status=0 (not installed/active).
    if (availability() != NATIVE_COMPATIBLE || !deadlock_aim::debug_enabled()) return;
    uint64 now = get_tickcount64();
    if (now - g_last_debug_ms < 1000) return;
    for (uint attempt = 0; attempt < 2; attempt++) {
        uint first = globals::process.proc.ru32(g_state + SHARED_TELEMETRY_SEQUENCE);
        if ((first & 1) != 0) continue;
        uint loop_first = globals::process.proc.ru32(g_state + SHARED_LOOP_SEQUENCE);
        if ((loop_first & 1) != 0) continue;
        int status = globals::process.proc.r32(g_state + SHARED_STATUS);
        int error = globals::process.proc.r32(g_state + SHARED_ERROR);
        uint64 invocations = globals::process.proc.ru64(g_state + SHARED_SAMPLE_INVOCATIONS);
        uint64 gated = globals::process.proc.ru64(g_state + SHARED_SAMPLE_GATED);
        uint64 fire_enabled = globals::process.proc.ru64(g_state + SHARED_SAMPLE_FIRE_ENABLED);
        uint64 dropped = globals::process.proc.ru64(g_state + SHARED_SAMPLE_DROPPED);
        uint sequence = globals::process.proc.ru32(g_state + SHARED_SAMPLE_SEQUENCE);
        if ((sequence & 1) != 0) continue;
        uint thread_id = globals::process.proc.ru32(g_state + SHARED_SAMPLE_THREAD);
        uint index = globals::process.proc.ru32(g_state + SHARED_SAMPLE_INDEX);
        uint count = globals::process.proc.ru32(g_state + SHARED_SAMPLE_COUNT);
        uint r15_gate = globals::process.proc.ru32(g_state + SHARED_SAMPLE_R15_GATE);
        uint snapshot_enabled = globals::process.proc.ru32(g_state + SHARED_SAMPLE_SNAPSHOT_ENABLED);
        uint64 record = globals::process.proc.ru64(g_state + SHARED_SAMPLE_RECORD);
        uint64 entry = globals::process.proc.ru64(g_state + SHARED_SAMPLE_ENTRY);
        uint64 staging = globals::process.proc.ru64(g_state + SHARED_SAMPLE_STAGING);
        uint64 original_rsp = globals::process.proc.ru64(g_state + SHARED_SAMPLE_ORIGINAL_RSP);
        uint staging54 = globals::process.proc.ru32(g_state + SHARED_STAGING54);
        uint staging58 = globals::process.proc.ru32(g_state + SHARED_STAGING58);
        float sample_a = globals::process.proc.rf32(g_state + SHARED_SAMPLE_A);
        float sample_b = globals::process.proc.rf32(g_state + SHARED_SAMPLE_B);
        float baseline_a = globals::process.proc.rf32(g_state + SHARED_BASELINE_A);
        float baseline_b = globals::process.proc.rf32(g_state + SHARED_BASELINE_B);
        float target_pitch = globals::process.proc.rf32(g_state + SHARED_TARGET_PITCH);
        float target_yaw = globals::process.proc.rf32(g_state + SHARED_TARGET_YAW);
        uint64 loop_invocations = globals::process.proc.ru64(g_state + SHARED_LOOP_INVOCATIONS);
        uint64 loop_r15_nonzero = globals::process.proc.ru64(g_state + SHARED_LOOP_R15_NONZERO);
        uint64 loop_dropped = globals::process.proc.ru64(g_state + SHARED_LOOP_DROPPED);
        uint loop_index = globals::process.proc.ru32(g_state + SHARED_LOOP_INDEX);
        uint loop_count = globals::process.proc.ru32(g_state + SHARED_LOOP_COUNT);
        uint loop_r15_gate = globals::process.proc.ru32(g_state + SHARED_LOOP_R15_GATE);
        uint64 loop_record = globals::process.proc.ru64(g_state + SHARED_LOOP_RECORD);
        uint64 loop_staging = globals::process.proc.ru64(g_state + SHARED_LOOP_STAGING);
        uint64 loop_original_rsp = globals::process.proc.ru64(g_state + SHARED_LOOP_ORIGINAL_RSP);
        uint64 loop_entry_rcx = globals::process.proc.ru64(g_state + SHARED_LOOP_ENTRY_RCX);
        uint loop_snapshot_enabled = globals::process.proc.ru32(g_state + SHARED_LOOP_SNAPSHOT_ENABLED);
        uint loop_published_index = globals::process.proc.ru32(g_state + SHARED_LOOP_PUBLISHED_INDEX);
        float loop_target_pitch = globals::process.proc.rf32(g_state + SHARED_LOOP_TARGET_PITCH);
        float loop_target_yaw = globals::process.proc.rf32(g_state + SHARED_LOOP_TARGET_YAW);
        uint integrity_flags = globals::process.proc.ru32(g_state + SHARED_INTEGRITY_FLAGS);
        uint integrity_error = globals::process.proc.ru32(g_state + SHARED_INTEGRITY_ERROR);
        uint integrity_stage = globals::process.proc.ru32(g_state + SHARED_INTEGRITY_STAGE);
        uint64 integrity_checks = globals::process.proc.ru64(g_state + SHARED_INTEGRITY_CHECKS);
        uint64 integrity_ok = globals::process.proc.ru64(g_state + SHARED_INTEGRITY_OK);
        uint64 integrity_failures = globals::process.proc.ru64(g_state + SHARED_INTEGRITY_FAILURES);
        uint64 integrity_callsite = globals::process.proc.ru64(g_state + SHARED_INTEGRITY_CALLSITE);
        uint64 integrity_decoded_relay = globals::process.proc.ru64(g_state + SHARED_INTEGRITY_DECODED_RELAY);
        uint64 integrity_expected_relay = globals::process.proc.ru64(g_state + SHARED_INTEGRITY_EXPECTED_RELAY);
        uint64 integrity_expected_trampoline = globals::process.proc.ru64(g_state + SHARED_INTEGRITY_EXPECTED_TRAMPOLINE);
        string integrity_observed_call = format_remote_bytes(g_state + SHARED_INTEGRITY_OBSERVED_CALL, 5);
        string integrity_expected_call = format_remote_bytes(g_state + SHARED_INTEGRITY_EXPECTED_CALL, 5);
        string integrity_observed_relay = format_remote_bytes(g_state + SHARED_INTEGRITY_OBSERVED_RELAY, 14);
        string integrity_expected_relay_bytes = format_expected_relay_bytes(integrity_expected_trampoline);
        uint sample_last = globals::process.proc.ru32(g_state + SHARED_SAMPLE_SEQUENCE);
        uint loop_last = globals::process.proc.ru32(g_state + SHARED_LOOP_SEQUENCE);
        uint last = globals::process.proc.ru32(g_state + SHARED_TELEMETRY_SEQUENCE);
        if (sequence != sample_last || (sample_last & 1) != 0) continue;
        if (loop_first != loop_last || (loop_last & 1) != 0) continue;
        if (first != last || (last & 1) != 0) continue;
        g_last_debug_ms = now;
        log_console("[aim.native] installed=" + (status == 1 ? 1 : 0) + " status=" + status + " error=" + error + " integrity_checks=" + integrity_checks + " integrity_ok=" + integrity_ok + " integrity_failures=" + integrity_failures + " integrity_flags=" + integrity_flags + " integrity_error=" + integrity_error + " integrity_stage=" + integrity_stage + " callsite=" + formatUInt(integrity_callsite, "0H", 16) + " decoded_relay=" + formatUInt(integrity_decoded_relay, "0H", 16) + " expected_relay=" + formatUInt(integrity_expected_relay, "0H", 16) + " expected_trampoline=" + formatUInt(integrity_expected_trampoline, "0H", 16) + " observed_call=" + integrity_observed_call + " expected_call=" + integrity_expected_call + " observed_relay=" + integrity_observed_relay + " expected_relay_bytes=" + integrity_expected_relay_bytes + " sample_fields=historical_inactive sample_invocations=" + invocations + " gated=" + gated + " fire_enabled=" + fire_enabled + " dropped=" + dropped + " sequence=" + sequence + " thread=" + thread_id + " index=" + index + " count=" + count + " r15_gate=" + r15_gate + " snapshot_enabled=" + snapshot_enabled + " record=" + formatUInt(record, "0H", 16) + " entry=" + formatUInt(entry, "0H", 16) + " staging=" + formatUInt(staging, "0H", 16) + " original_rsp=" + formatUInt(original_rsp, "0H", 16) + " staging54=" + staging54 + " staging58=" + staging58 + " sample=(" + formatFloat(sample_a, "", 0, 2) + "," + formatFloat(sample_b, "", 0, 2) + ") baseline=(" + formatFloat(baseline_a, "", 0, 2) + "," + formatFloat(baseline_b, "", 0, 2) + ") target=(" + formatFloat(target_pitch, "", 0, 2) + "," + formatFloat(target_yaw, "", 0, 2) + ") loop_invocations=" + loop_invocations + " loop_r15_nonzero=" + loop_r15_nonzero + " loop_dropped=" + loop_dropped + " loop_sequence=" + loop_last + " loop_index=" + loop_index + " loop_count=" + loop_count + " loop_r15_gate=" + loop_r15_gate + " loop_record=" + formatUInt(loop_record, "0H", 16) + " loop_staging=" + formatUInt(loop_staging, "0H", 16) + " loop_original_rsp=" + formatUInt(loop_original_rsp, "0H", 16) + " loop_entry_rcx=" + formatUInt(loop_entry_rcx, "0H", 16) + " loop_snapshot_enabled=" + loop_snapshot_enabled + " loop_published_index=" + loop_published_index + " loop_target=(" + formatFloat(loop_target_pitch, "", 0, 2) + "," + formatFloat(loop_target_yaw, "", 0, 2) + ") pair_fields=historical_unreachable");
        return;
    }
}

void uninstall() {
    write_shared(false, 0.0f, 0.0f);
    g_state = 0;
    g_module_base = 0;
}

}
