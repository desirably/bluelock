#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <tlhelp32.h>
#include <cmath>
#include <cstddef>
#include <cstdint>
#include <cstring>
#include <limits>
#include <vector>

// build.py supplies a cryptographically fresh 128-bit value for every managed
// build. The defaults permit an intentional ad-hoc compile, but are rejected by
// the managed builder and injector so they can never masquerade as a build ID.
#ifndef BLUELOCK_BUILD_ID_LO
#define BLUELOCK_BUILD_ID_LO 0x4B4C554244454641ULL
#endif
#ifndef BLUELOCK_BUILD_ID_HI
#define BLUELOCK_BUILD_ID_HI 0x554C545F44454641ULL
#endif

extern "C" volatile LONG g_sample_writer = 0;
extern "C" volatile LONG g_loop_writer = 0;

namespace {
constexpr DWORD kMagic = 0x4B4C5542; // "BULK"
constexpr DWORD kVersion = 10;
// ABI v10 observes the broader per-record loop body. The old D73 hook was
// post-gated by test r15b,r15b; je ..., so it could be valid yet unreachable.
constexpr DWORD kCallRva = 0x1613C88;
constexpr BYTE kOriginalCall[5] = {0x48, 0x8B, 0x74, 0x24, 0x30};
constexpr uintptr_t kResumeRva = 0x1613C8D;
constexpr SIZE_T kRelaySize = 14;

// External publication ABI. The writer fills the inactive 12-byte Snapshot,
// then atomically stores published_index. A reader validates the index before
// and after copying its slot, so it never applies a partially updated angle.
struct Snapshot {
    DWORD enabled;
    float pitch;
    float yaw;
};
struct SharedState {
    DWORD magic;                              // 0
    DWORD version;                            // 4
    volatile LONG published_index;            // 8: 0 or 1
    volatile LONG published_generation;       // 12: diagnostic monotonic counter
    Snapshot slots[2];                        // 16, 28 (stable compatibility prefix)
    volatile LONG status;                     // 40
    volatile LONG error;                      // 44
    volatile LONG telemetry_sequence;         // 48: even stable, odd writer active
    volatile LONG failure_count;              // 52
    alignas(8) volatile LONG64 apply_count;   // 56
    alignas(8) volatile LONG64 base_apply_count; // 64
    alignas(8) volatile LONG64 camera_apply_count; // 72
    alignas(8) volatile ULONG_PTR last_cmd;   // 80
    alignas(8) volatile ULONG_PTR last_base_angle; // 88
    alignas(8) volatile ULONG_PTR last_camera_angle; // 96
    float last_base_before_pitch;             // 104
    float last_base_before_yaw;               // 108
    float last_base_after_pitch;              // 112
    float last_base_after_yaw;                // 116
    float last_camera_before_pitch;           // 120
    float last_camera_before_yaw;             // 124
    float last_camera_after_pitch;            // 128
    float last_camera_after_yaw;              // 132
    volatile LONG failure_mask;               // 136
    volatile LONG failure_stage;              // 140
    volatile LONG history_count;              // 144: owner+0x20 sample count
    volatile LONG history_valid_entries;      // 148: valid existing entries visited
    volatile LONG history_updated_entries;    // 152: zero-delta entries written
    volatile LONG history_failure_count;      // 156: failures while enumerating history
    alignas(8) volatile ULONG_PTR last_history_entry; // 160
    float last_history_before_pitch_delta;    // 168
    float last_history_before_yaw_delta;      // 172
    float last_history_after_pitch_delta;     // 176
    float last_history_after_yaw_delta;       // 180
    // ABI v6 append-only pre-finalizer timing experiment. The v5 prefix above
    // remains the post-finalizer/current compatibility view.
    alignas(8) volatile ULONG_PTR pre_history_owner; // 184
    alignas(8) volatile ULONG_PTR pre_history_vector; // 192
    volatile LONG pre_history_count;         // 200
    volatile LONG pre_history_valid_entries; // 204
    volatile LONG pre_history_updated_entries; // 208
    volatile LONG pre_history_failure_count; // 212
    alignas(8) volatile ULONG_PTR pre_last_history_entry; // 216
    float pre_history_before_pitch_delta;    // 224
    float pre_history_before_yaw_delta;      // 228
    float pre_history_after_pitch_delta;     // 232
    float pre_history_after_yaw_delta;       // 236
    float pre_base_after_pitch;              // 240
    float pre_base_after_yaw;                // 244
    volatile LONG pre_base_target_written;   // 248
    volatile LONG pre_camera_target_written; // 252
    // 0 unavailable, 1 original preserved the pre target, 2 it changed it.
    volatile LONG pre_base_finalizer_state;  // 256
    float pre_base_post_original_pitch;      // 260
    float pre_base_post_original_yaw;        // 264
    alignas(8) volatile LONG64 pre_apply_count; // 272
    alignas(8) volatile LONG64 pre_base_apply_count; // 280
    alignas(8) volatile LONG64 pre_camera_apply_count; // 288
    // Pre-phase aggregate diagnostics. The v5-prefix failure fields above are
    // intentionally reserved for post-finalizer results only.
    volatile LONG pre_failure_mask;           // 296
    volatile LONG pre_failure_stage;          // 300
    volatile LONG pre_failure_count;          // 304
    // ABI v7 append-only callsite-pair experiment. The complete 312-byte v6
    // prefix above is retained as compatibility/previous-experiment telemetry.
    alignas(8) volatile LONG64 pair_invocation_count; // 312
    alignas(8) volatile LONG64 pair_mutation_count;   // 320
    volatile LONG pair_failure_count;          // 328
    volatile LONG pair_failure_mask;           // 332
    volatile LONG pair_failure_stage;          // 336
    volatile LONG pair_thread_id;              // 340
    alignas(8) volatile ULONG_PTR pair_last_command; // 344
    alignas(8) volatile ULONG_PTR pair_last_pointer; // 352
    float pair_before_pitch;                   // 360
    float pair_before_yaw;                     // 364
    float pair_target_pitch;                   // 368
    float pair_target_yaw;                     // 372
    float pair_after_pitch;                    // 376
    float pair_after_yaw;                      // 380
    alignas(8) volatile LONG64 sample_invocations;
    alignas(8) volatile LONG64 sample_gated;
    alignas(8) volatile LONG64 sample_fire_enabled;
    alignas(8) volatile LONG64 sample_dropped;
    volatile LONG sample_sequence;
    volatile LONG sample_thread;
    volatile LONG sample_index;
    volatile LONG sample_count;
    volatile LONG sample_r15_gate;
    volatile LONG sample_snapshot_enabled;
    volatile LONG sample_published_index;
    volatile LONG sample_reserved;
    alignas(8) volatile ULONG_PTR sample_record;
    alignas(8) volatile ULONG_PTR sample_entry;
    alignas(8) volatile ULONG_PTR sample_staging;
    alignas(8) volatile ULONG_PTR sample_original_rsp;
    volatile LONG staging54;
    volatile DWORD staging58;
    float sample_a;
    float sample_b;
    float baseline_a;
    float baseline_b;
    float target_pitch;
    float target_yaw;
    // ABI v9 append-only runtime integrity diagnostics. The v8 prefix above
    // is byte-for-byte stable through offset 511.
    alignas(8) volatile LONG64 integrity_checks; // 512
    alignas(8) volatile LONG64 integrity_ok; // 520
    alignas(8) volatile LONG64 integrity_failures; // 528
    alignas(8) volatile ULONG_PTR integrity_callsite; // 536
    alignas(8) volatile ULONG_PTR integrity_relay; // 544
    BYTE integrity_observed_call[5]; // 552
    BYTE integrity_expected_call[5]; // 557
    BYTE integrity_call_padding[6]; // 562
    alignas(8) volatile ULONG_PTR integrity_decoded_relay; // 568
    alignas(8) volatile ULONG_PTR integrity_expected_relay; // 576
    BYTE integrity_observed_relay[14]; // 584
    BYTE integrity_relay_padding[2]; // 598
    alignas(8) volatile ULONG_PTR integrity_expected_trampoline; // 600
    volatile LONG integrity_flags; // 608
    volatile LONG integrity_error; // 612
    volatile LONG integrity_stage; // 616
    volatile LONG integrity_reserved; // 620
    BYTE integrity_tail[16]; // 624..639
    // ABI v10 append-only broad loop-body observation. The v9 prefix above is
    // byte-for-byte stable through offset 639; these fields never mutate game state.
    alignas(8) volatile LONG64 loop_invocations; // 640
    alignas(8) volatile LONG64 loop_r15_nonzero; // 648
    alignas(8) volatile LONG64 loop_dropped; // 656
    volatile LONG loop_sequence; // 664: even stable, odd private writer
    volatile LONG loop_index; // 668: r14d
    volatile LONG loop_count; // 672: intentionally zero; no unsafe dereference
    volatile LONG loop_r15_gate; // 676: original r15b
    alignas(8) volatile ULONG_PTR loop_record; // 680: rdi
    alignas(8) volatile ULONG_PTR loop_staging; // 688: r13
    alignas(8) volatile ULONG_PTR loop_original_rsp; // 696
    alignas(8) volatile ULONG_PTR loop_entry_rcx; // 704
    volatile LONG loop_snapshot_enabled; // 712
    volatile LONG loop_published_index; // 716
    float loop_target_pitch; // 720
    float loop_target_yaw; // 724
    BYTE loop_reserved[40]; // 728..767
};
static_assert(sizeof(Snapshot) == 12, "shared snapshot ABI changed");
static_assert(offsetof(SharedState, magic) == 0 && offsetof(SharedState, version) == 4, "shared header ABI changed");
static_assert(offsetof(SharedState, published_index) == 8 && offsetof(SharedState, published_generation) == 12, "shared publication ABI changed");
static_assert(offsetof(SharedState, slots) == 16 && offsetof(SharedState, slots) + sizeof(Snapshot) == 28, "shared slot ABI changed");
static_assert(offsetof(SharedState, status) == 40 && offsetof(SharedState, error) == 44, "shared status ABI changed");
static_assert(offsetof(SharedState, telemetry_sequence) == 48 && offsetof(SharedState, failure_count) == 52, "shared telemetry header ABI changed");
static_assert(offsetof(SharedState, apply_count) == 56 && offsetof(SharedState, base_apply_count) == 64 && offsetof(SharedState, camera_apply_count) == 72, "shared counter ABI changed");
static_assert(offsetof(SharedState, last_cmd) == 80 && offsetof(SharedState, last_base_angle) == 88 && offsetof(SharedState, last_camera_angle) == 96, "shared pointer telemetry ABI changed");
static_assert(offsetof(SharedState, last_base_before_pitch) == 104 && offsetof(SharedState, last_base_before_yaw) == 108 && offsetof(SharedState, last_base_after_pitch) == 112 && offsetof(SharedState, last_base_after_yaw) == 116, "shared base angle telemetry ABI changed");
static_assert(offsetof(SharedState, last_camera_before_pitch) == 120 && offsetof(SharedState, last_camera_before_yaw) == 124 && offsetof(SharedState, last_camera_after_pitch) == 128 && offsetof(SharedState, last_camera_after_yaw) == 132, "shared camera angle telemetry ABI changed");
static_assert(offsetof(SharedState, failure_mask) == 136 && offsetof(SharedState, failure_stage) == 140, "shared failure telemetry ABI changed");
static_assert(offsetof(SharedState, history_count) == 144 && offsetof(SharedState, history_valid_entries) == 148 && offsetof(SharedState, history_updated_entries) == 152 && offsetof(SharedState, history_failure_count) == 156, "shared history count telemetry ABI changed");
static_assert(offsetof(SharedState, last_history_entry) == 160 && offsetof(SharedState, last_history_before_pitch_delta) == 168 && offsetof(SharedState, last_history_before_yaw_delta) == 172 && offsetof(SharedState, last_history_after_pitch_delta) == 176 && offsetof(SharedState, last_history_after_yaw_delta) == 180, "shared history delta telemetry ABI changed");
static_assert(offsetof(SharedState, pre_history_owner) == 184 && offsetof(SharedState, pre_history_vector) == 192 && offsetof(SharedState, pre_history_count) == 200 && offsetof(SharedState, pre_history_valid_entries) == 204 && offsetof(SharedState, pre_history_updated_entries) == 208 && offsetof(SharedState, pre_history_failure_count) == 212, "shared pre history count telemetry ABI changed");
static_assert(offsetof(SharedState, pre_last_history_entry) == 216 && offsetof(SharedState, pre_history_before_pitch_delta) == 224 && offsetof(SharedState, pre_history_before_yaw_delta) == 228 && offsetof(SharedState, pre_history_after_pitch_delta) == 232 && offsetof(SharedState, pre_history_after_yaw_delta) == 236, "shared pre history delta telemetry ABI changed");
static_assert(offsetof(SharedState, pre_base_after_pitch) == 240 && offsetof(SharedState, pre_base_after_yaw) == 244 && offsetof(SharedState, pre_base_target_written) == 248 && offsetof(SharedState, pre_camera_target_written) == 252 && offsetof(SharedState, pre_base_finalizer_state) == 256 && offsetof(SharedState, pre_base_post_original_pitch) == 260 && offsetof(SharedState, pre_base_post_original_yaw) == 264, "shared pre angle telemetry ABI changed");
static_assert(offsetof(SharedState, pre_apply_count) == 272 && offsetof(SharedState, pre_base_apply_count) == 280 && offsetof(SharedState, pre_camera_apply_count) == 288, "shared pre counter ABI changed");
static_assert(offsetof(SharedState, pre_failure_mask) == 296 && offsetof(SharedState, pre_failure_stage) == 300 && offsetof(SharedState, pre_failure_count) == 304, "shared pre failure telemetry ABI changed");
static_assert(offsetof(SharedState, pair_invocation_count) == 312 && offsetof(SharedState, pair_mutation_count) == 320, "shared pair counter ABI changed");
static_assert(offsetof(SharedState, pair_failure_count) == 328 && offsetof(SharedState, pair_failure_mask) == 332 && offsetof(SharedState, pair_failure_stage) == 336 && offsetof(SharedState, pair_thread_id) == 340, "shared pair failure ABI changed");
static_assert(offsetof(SharedState, pair_last_command) == 344 && offsetof(SharedState, pair_last_pointer) == 352, "shared pair pointer ABI changed");
static_assert(offsetof(SharedState, pair_before_pitch) == 360 && offsetof(SharedState, pair_before_yaw) == 364 && offsetof(SharedState, pair_target_pitch) == 368 && offsetof(SharedState, pair_target_yaw) == 372 && offsetof(SharedState, pair_after_pitch) == 376 && offsetof(SharedState, pair_after_yaw) == 380, "shared pair value ABI changed");
static_assert(offsetof(SharedState, sample_invocations) == 384 && offsetof(SharedState, sample_gated) == 392 && offsetof(SharedState, sample_fire_enabled) == 400 && offsetof(SharedState, sample_dropped) == 408, "sample counter ABI changed");
static_assert(offsetof(SharedState, sample_sequence) == 416 && offsetof(SharedState, sample_thread) == 420 && offsetof(SharedState, sample_index) == 424 && offsetof(SharedState, sample_count) == 428 && offsetof(SharedState, sample_r15_gate) == 432 && offsetof(SharedState, sample_snapshot_enabled) == 436 && offsetof(SharedState, sample_published_index) == 440 && offsetof(SharedState, sample_reserved) == 444, "sample header ABI changed");
static_assert(offsetof(SharedState, sample_record) == 448 && offsetof(SharedState, sample_entry) == 456 && offsetof(SharedState, sample_staging) == 464 && offsetof(SharedState, sample_original_rsp) == 472, "sample pointer ABI changed");
static_assert(offsetof(SharedState, staging54) == 480 && offsetof(SharedState, staging58) == 484 && offsetof(SharedState, sample_a) == 488 && offsetof(SharedState, sample_b) == 492 && offsetof(SharedState, baseline_a) == 496 && offsetof(SharedState, baseline_b) == 500 && offsetof(SharedState, target_pitch) == 504 && offsetof(SharedState, target_yaw) == 508, "sample value ABI changed");
static_assert(offsetof(SharedState, integrity_checks) == 512 && offsetof(SharedState, integrity_ok) == 520 && offsetof(SharedState, integrity_failures) == 528, "integrity counters ABI changed");
    static_assert(offsetof(SharedState, integrity_callsite) == 536 && offsetof(SharedState, integrity_relay) == 544, "integrity pointer ABI changed");
    static_assert(offsetof(SharedState, integrity_observed_call) == 552 && offsetof(SharedState, integrity_expected_call) == 557, "integrity call bytes ABI changed");
    static_assert(offsetof(SharedState, integrity_decoded_relay) == 568 && offsetof(SharedState, integrity_expected_relay) == 576 && offsetof(SharedState, integrity_observed_relay) == 584, "integrity relay ABI changed");
    static_assert(offsetof(SharedState, integrity_expected_trampoline) == 600 && offsetof(SharedState, integrity_flags) == 608 && offsetof(SharedState, integrity_error) == 612 && offsetof(SharedState, integrity_stage) == 616, "integrity result ABI changed");
    static_assert(offsetof(SharedState, loop_invocations) == 640 && offsetof(SharedState, loop_r15_nonzero) == 648 && offsetof(SharedState, loop_dropped) == 656, "loop counter ABI changed");
    static_assert(offsetof(SharedState, loop_sequence) == 664 && offsetof(SharedState, loop_index) == 668 && offsetof(SharedState, loop_count) == 672 && offsetof(SharedState, loop_r15_gate) == 676, "loop scalar ABI changed");
    static_assert(offsetof(SharedState, loop_record) == 680 && offsetof(SharedState, loop_staging) == 688 && offsetof(SharedState, loop_original_rsp) == 696 && offsetof(SharedState, loop_entry_rcx) == 704, "loop pointer ABI changed");
    static_assert(offsetof(SharedState, loop_snapshot_enabled) == 712 && offsetof(SharedState, loop_published_index) == 716 && offsetof(SharedState, loop_target_pitch) == 720 && offsetof(SharedState, loop_target_yaw) == 724, "loop snapshot ABI changed");
    static_assert(sizeof(SharedState) == 768 && alignof(SharedState) >= alignof(ULONG_PTR), "shared state size/alignment changed");

enum Status : LONG {
    status_waiting = 0,
    status_installed = 1,
    status_shutdown = 2,
    status_client_missing = -1,
    status_call_mismatch = -2,
    status_relay_failed = -3,
    status_protect_failed = -4,
    status_suspend_failed = -5,
    status_restore_mismatch = -6,
};

enum ApplyFailureStage : LONG {
    apply_failure_none = 0,
    apply_failure_snapshot = 1,
    apply_failure_command_range = 2,
    apply_failure_command_alignment = 3,
    apply_failure_nonfinite_snapshot = 4,
    apply_failure_missing_base = 5,
    apply_failure_missing_base_angle = 6,
    apply_failure_missing_camera_angle = 7,
    apply_failure_base_read = 8,
    apply_failure_base_write = 9,
    apply_failure_camera_read = 10,
    apply_failure_camera_write = 11,
    apply_failure_history_count_read = 12,
    apply_failure_history_count_invalid = 13,
    apply_failure_history_vector_read = 14,
    apply_failure_history_vector_invalid = 15,
    apply_failure_history_entry_invalid = 16,
    apply_failure_history_presence_read = 17,
    apply_failure_history_delta_read = 18,
    apply_failure_history_delta_write = 19,
    apply_failure_history_delta_restore = 20,
};

enum PairFailureStage : LONG {
    pair_failure_none = 0,
    pair_failure_snapshot = 1,
    pair_failure_range = 2,
    pair_failure_snapshot_nonfinite = 3,
    pair_failure_original_nonfinite = 4,
};

enum PairFailureMask : LONG {
    pair_mask_snapshot = 1 << 0,
    pair_mask_range = 1 << 1,
    pair_mask_snapshot_nonfinite = 1 << 2,
    pair_mask_original_nonfinite = 1 << 3,
};

enum ApplyFailureMask : LONG {
    apply_mask_snapshot = 1 << 0,
    apply_mask_command_range = 1 << 1,
    apply_mask_command_alignment = 1 << 2,
    apply_mask_nonfinite_snapshot = 1 << 3,
    apply_mask_missing_base = 1 << 4,
    apply_mask_missing_base_angle = 1 << 5,
    apply_mask_missing_camera_angle = 1 << 6,
    apply_mask_base_read = 1 << 7,
    apply_mask_base_write = 1 << 8,
    apply_mask_camera_read = 1 << 9,
    apply_mask_camera_write = 1 << 10,
    apply_mask_history_count_read = 1 << 11,
    apply_mask_history_count_invalid = 1 << 12,
    apply_mask_history_vector_read = 1 << 13,
    apply_mask_history_vector_invalid = 1 << 14,
    apply_mask_history_entry_invalid = 1 << 15,
    apply_mask_history_presence_read = 1 << 16,
    apply_mask_history_delta_read = 1 << 17,
    apply_mask_history_delta_write = 1 << 18,
    apply_mask_history_delta_restore = 1 << 19,
};

using PairHelperFn = void (__fastcall *)(void* command, float* pair);
extern "C" __declspec(dllexport) volatile SharedState bluelock_shared_state;
BYTE* g_callsite = nullptr;
BYTE* g_relay = nullptr;
PairHelperFn g_original = nullptr;
extern "C" __declspec(dllexport) void* bluelock_sample_resume = nullptr;
extern "C" void bluelock_sample_trampoline();
volatile LONG g_detaching = 0;
volatile LONG g_installing = 0;
volatile LONG g_installed = 0;
extern "C" __declspec(dllexport) volatile LONG g_in_flight = 0;
volatile LONG g_telemetry_lock = 0;
extern "C" volatile LONG g_loop_writer;
static_assert(offsetof(SharedState, sample_sequence) == 416 && offsetof(SharedState, sample_dropped) == 408, "sample writer ABI changed");

enum IntegrityFlags : LONG {
    integrity_callsite_e9_valid = 1 << 0,
    integrity_relay_ff25_valid = 1 << 1,
    integrity_relay_target_valid = 1 << 2,
    integrity_resume_valid = 1 << 3,
};

void lock_telemetry() {
    while (InterlockedCompareExchange(&g_telemetry_lock, 1, 0) != 0) YieldProcessor();
    InterlockedIncrement(&bluelock_shared_state.telemetry_sequence);
}

void unlock_telemetry() {
    MemoryBarrier();
    InterlockedIncrement(&bluelock_shared_state.telemetry_sequence);
    InterlockedExchange(&g_telemetry_lock, 0);
}

void set_failure(Status status, DWORD error = GetLastError()) {
    lock_telemetry();
    InterlockedExchange(&bluelock_shared_state.error, static_cast<LONG>(error));
    InterlockedExchange(&bluelock_shared_state.status, status);
    unlock_telemetry();
}

void set_status(Status status) {
    lock_telemetry();
    InterlockedExchange(&bluelock_shared_state.status, status);
    unlock_telemetry();
}

void set_error(DWORD error) {
    lock_telemetry();
    InterlockedExchange(&bluelock_shared_state.error, static_cast<LONG>(error));
    unlock_telemetry();
}

bool page_has(DWORD protect, bool write) {
    if (protect & (PAGE_GUARD | PAGE_NOACCESS)) return false;
    const DWORD base = protect & 0xff;
    if (write) return base == PAGE_READWRITE || base == PAGE_WRITECOPY || base == PAGE_EXECUTE_READWRITE || base == PAGE_EXECUTE_WRITECOPY;
    return base == PAGE_READONLY || base == PAGE_READWRITE || base == PAGE_WRITECOPY || base == PAGE_EXECUTE_READ || base == PAGE_EXECUTE_READWRITE || base == PAGE_EXECUTE_WRITECOPY;
}

bool valid_range(const void* ptr, SIZE_T size, bool write) {
    if (!ptr || !size) return false;
    uintptr_t cursor = reinterpret_cast<uintptr_t>(ptr);
    const uintptr_t end = cursor + size - 1;
    if (end < cursor) return false;
    while (cursor <= end) {
        MEMORY_BASIC_INFORMATION mbi{};
        if (!VirtualQuery(reinterpret_cast<const void*>(cursor), &mbi, sizeof(mbi))) return false;
        if (mbi.State != MEM_COMMIT || !page_has(mbi.Protect, write)) return false;
        const uintptr_t region_end = reinterpret_cast<uintptr_t>(mbi.BaseAddress) + mbi.RegionSize - 1;
        if (region_end < cursor) return false;
        if (region_end >= end) return true;
        cursor = region_end + 1;
    }
    return false;
}

template <typename T>
bool safe_read(const void* from, T& out) {
    if (!valid_range(from, sizeof(T), false)) return false;
    SIZE_T got = 0;
    return ReadProcessMemory(GetCurrentProcess(), from, &out, sizeof(T), &got) && got == sizeof(T);
}

struct QAngleValues {
    float pitch;
    float yaw;
    float roll;
};
static_assert(sizeof(QAngleValues) == 12, "QAngle payload changed");

bool safe_write_angles(void* to, float pitch, float yaw) {
    const QAngleValues values{pitch, yaw, 0.0f};
    if (!valid_range(to, sizeof(values), true)) return false;
    SIZE_T written = 0;
    return WriteProcessMemory(GetCurrentProcess(), to, &values, sizeof(values), &written) && written == sizeof(values);
}

bool read_snapshot(Snapshot& snapshot) {
    // Generation closes the index ABA window if a writer publishes twice while
    // this wrapper is copying a slot. AngelScript updates generation before the
    // index after its complete inactive-slot write.
    const LONG generation = InterlockedCompareExchange(&bluelock_shared_state.published_generation, 0, 0);
    const LONG first = InterlockedCompareExchange(&bluelock_shared_state.published_index, 0, 0);
    if (first < 0 || first > 1) return false;
    std::memcpy(&snapshot, const_cast<Snapshot*>(&bluelock_shared_state.slots[first]), sizeof(snapshot));
    MemoryBarrier();
    return generation == InterlockedCompareExchange(&bluelock_shared_state.published_generation, 0, 0)
        && first == InterlockedCompareExchange(&bluelock_shared_state.published_index, 0, 0);
}

struct TelemetryResult {
    bool update_cmd = false;
    uintptr_t cmd = 0;
    bool base_applied = false;
    bool camera_applied = false;
    uintptr_t base_angle = 0;
    uintptr_t camera_angle = 0;
    QAngleValues base_before{};
    QAngleValues base_after{};
    QAngleValues camera_before{};
    QAngleValues camera_after{};
    bool update_history = false;
    LONG history_count = 0;
    LONG history_valid_entries = 0;
    LONG history_updated_entries = 0;
    LONG history_failure_count = 0;
    uintptr_t last_history_entry = 0;
    QAngleValues history_before{};
    QAngleValues history_after{};
    uintptr_t history_owner = 0;
    uintptr_t history_vector = 0;
    LONG failure_count = 0;
    LONG failure_mask = 0;
    LONG failure_stage = apply_failure_none;
};

void record_apply_failure(TelemetryResult& result, ApplyFailureStage stage, ApplyFailureMask mask, bool history = false) {
    ++result.failure_count;
    if (history) ++result.history_failure_count;
    result.failure_mask |= mask;
    result.failure_stage = stage;
}

void commit_telemetry(const TelemetryResult& pre, const TelemetryResult& post, LONG pre_base_finalizer_state, const QAngleValues& pre_base_post_original) {
    if (!pre.update_cmd && !pre.base_applied && !pre.camera_applied && !pre.update_history && pre.failure_count == 0
        && !post.update_cmd && !post.base_applied && !post.camera_applied && !post.update_history && post.failure_count == 0) return;
    const TelemetryResult& result = post;

    // All fields consumed by the external reader are committed under one writer
    // lock and one odd/even sequence interval. This also serializes increments.
    lock_telemetry();
    if (result.update_cmd) {
        InterlockedExchangePointer(reinterpret_cast<PVOID volatile*>(&bluelock_shared_state.last_cmd), reinterpret_cast<void*>(result.cmd));
    }
    if (result.base_applied) {
        ++bluelock_shared_state.base_apply_count;
        InterlockedExchangePointer(reinterpret_cast<PVOID volatile*>(&bluelock_shared_state.last_base_angle), reinterpret_cast<void*>(result.base_angle));
        bluelock_shared_state.last_base_before_pitch = result.base_before.pitch;
        bluelock_shared_state.last_base_before_yaw = result.base_before.yaw;
        bluelock_shared_state.last_base_after_pitch = result.base_after.pitch;
        bluelock_shared_state.last_base_after_yaw = result.base_after.yaw;
    }
    if (result.camera_applied) {
        ++bluelock_shared_state.camera_apply_count;
        InterlockedExchangePointer(reinterpret_cast<PVOID volatile*>(&bluelock_shared_state.last_camera_angle), reinterpret_cast<void*>(result.camera_angle));
        bluelock_shared_state.last_camera_before_pitch = result.camera_before.pitch;
        bluelock_shared_state.last_camera_before_yaw = result.camera_before.yaw;
        bluelock_shared_state.last_camera_after_pitch = result.camera_after.pitch;
        bluelock_shared_state.last_camera_after_yaw = result.camera_after.yaw;
    }
    if (result.update_history) {
        bluelock_shared_state.history_count = result.history_count;
        bluelock_shared_state.history_valid_entries = result.history_valid_entries;
        bluelock_shared_state.history_updated_entries = result.history_updated_entries;
        bluelock_shared_state.history_failure_count += result.history_failure_count;
        InterlockedExchangePointer(reinterpret_cast<PVOID volatile*>(&bluelock_shared_state.last_history_entry), reinterpret_cast<void*>(result.last_history_entry));
        bluelock_shared_state.last_history_before_pitch_delta = result.history_before.pitch;
        bluelock_shared_state.last_history_before_yaw_delta = result.history_before.yaw;
        bluelock_shared_state.last_history_after_pitch_delta = result.history_after.pitch;
        bluelock_shared_state.last_history_after_yaw_delta = result.history_after.yaw;
    }
    if (result.base_applied || result.camera_applied) ++bluelock_shared_state.apply_count;
    if (pre.update_history) {
        InterlockedExchangePointer(reinterpret_cast<PVOID volatile*>(&bluelock_shared_state.pre_history_owner), reinterpret_cast<void*>(pre.history_owner));
        InterlockedExchangePointer(reinterpret_cast<PVOID volatile*>(&bluelock_shared_state.pre_history_vector), reinterpret_cast<void*>(pre.history_vector));
        bluelock_shared_state.pre_history_count = pre.history_count;
        bluelock_shared_state.pre_history_valid_entries = pre.history_valid_entries;
        bluelock_shared_state.pre_history_updated_entries = pre.history_updated_entries;
        bluelock_shared_state.pre_history_failure_count += pre.history_failure_count;
        InterlockedExchangePointer(reinterpret_cast<PVOID volatile*>(&bluelock_shared_state.pre_last_history_entry), reinterpret_cast<void*>(pre.last_history_entry));
        bluelock_shared_state.pre_history_before_pitch_delta = pre.history_before.pitch;
        bluelock_shared_state.pre_history_before_yaw_delta = pre.history_before.yaw;
        bluelock_shared_state.pre_history_after_pitch_delta = pre.history_after.pitch;
        bluelock_shared_state.pre_history_after_yaw_delta = pre.history_after.yaw;
    }
    bluelock_shared_state.pre_base_target_written = pre.base_applied ? 1 : 0;
    bluelock_shared_state.pre_camera_target_written = pre.camera_applied ? 1 : 0;
    bluelock_shared_state.pre_base_after_pitch = pre.base_after.pitch;
    bluelock_shared_state.pre_base_after_yaw = pre.base_after.yaw;
    bluelock_shared_state.pre_base_finalizer_state = pre_base_finalizer_state;
    bluelock_shared_state.pre_base_post_original_pitch = pre_base_post_original.pitch;
    bluelock_shared_state.pre_base_post_original_yaw = pre_base_post_original.yaw;
    if (pre.base_applied) ++bluelock_shared_state.pre_base_apply_count;
    if (pre.camera_applied) ++bluelock_shared_state.pre_camera_apply_count;
    if (pre.base_applied || pre.camera_applied) ++bluelock_shared_state.pre_apply_count;
    // The v5 prefix is strictly the post-finalizer compatibility view. Pre
    // failures have their own v6 mask/stage and must not affect post counters.
    if (pre.failure_count != 0) {
        bluelock_shared_state.pre_failure_count += pre.failure_count;
        bluelock_shared_state.pre_failure_mask |= pre.failure_mask;
        bluelock_shared_state.pre_failure_stage = pre.failure_stage;
    }
    if (result.failure_count != 0) {
        bluelock_shared_state.failure_count += result.failure_count;
        bluelock_shared_state.failure_mask |= result.failure_mask;
        bluelock_shared_state.failure_stage = result.failure_stage;
    }
    unlock_telemetry();
}

bool resolve_qangle(uintptr_t angle, uintptr_t& presence, uintptr_t& values) {
    if (!angle || angle > std::numeric_limits<uintptr_t>::max() - 0x23) return false;
    presence = angle + 0x10;
    values = angle + 0x18;
    return (presence & (alignof(LONG) - 1)) == 0
        && valid_range(reinterpret_cast<void*>(presence), sizeof(LONG), true)
        && valid_range(reinterpret_cast<void*>(values), sizeof(QAngleValues), true);
}

bool safe_write_history_deltas(void* to, const void* deltas) {
    constexpr SIZE_T kDeltaPairSize = sizeof(float) * 2;
    if (!valid_range(to, kDeltaPairSize, true)) return false;
    SIZE_T written = 0;
    return WriteProcessMemory(GetCurrentProcess(), to, deltas, kDeltaPairSize, &written) && written == kDeltaPairSize;
}

bool restore_history_deltas(void* to, const float original[2]) {
    float restored[2]{};
    return safe_write_history_deltas(to, original)
        && safe_read(to, restored)
        && std::memcmp(restored, original, sizeof(restored)) == 0;
}

bool apply_qangle(uintptr_t command_presence, LONG command_mask, uintptr_t angle,
                  const Snapshot& snapshot, bool base_path, TelemetryResult& result) {
    uintptr_t angle_presence = 0;
    uintptr_t angle_values = 0;
    if (!resolve_qangle(angle, angle_presence, angle_values)) {
        record_apply_failure(result, base_path ? apply_failure_missing_base_angle : apply_failure_missing_camera_angle,
            base_path ? apply_mask_missing_base_angle : apply_mask_missing_camera_angle);
        return false;
    }
    QAngleValues before{};
    if (!safe_read(reinterpret_cast<void*>(angle_values), before)) {
        record_apply_failure(result, base_path ? apply_failure_base_read : apply_failure_camera_read,
            base_path ? apply_mask_base_read : apply_mask_camera_read);
        return false;
    }

    // Presence is established before submission-visible component data. No
    // submessage is allocated: absent pointers are independently reported.
    InterlockedOr(reinterpret_cast<volatile LONG*>(command_presence), command_mask);
    InterlockedOr(reinterpret_cast<volatile LONG*>(angle_presence), 0x7);
    if (!safe_write_angles(reinterpret_cast<void*>(angle_values), snapshot.pitch, snapshot.yaw)) {
        record_apply_failure(result, base_path ? apply_failure_base_write : apply_failure_camera_write,
            base_path ? apply_mask_base_write : apply_mask_camera_write);
        return false;
    }
    QAngleValues after{};
    if (!safe_read(reinterpret_cast<void*>(angle_values), after)) {
        record_apply_failure(result, base_path ? apply_failure_base_read : apply_failure_camera_read,
            base_path ? apply_mask_base_read : apply_mask_camera_read);
        return false;
    }
    if (base_path) {
        result.base_applied = true;
        result.base_angle = angle;
        result.base_before = before;
        result.base_after = after;
    } else {
        result.camera_applied = true;
        result.camera_angle = angle;
        result.camera_before = before;
        result.camera_after = after;
    }
    return true;
}

// The finalizer relation is history_sample - base. For the initial correction,
// zeroing every valid existing delta reconstructs each history sample as the
// target base angle without guessing which entry will be consumed.
void apply_history_deltas(uintptr_t owner, TelemetryResult& result) {
    constexpr LONG kHistoryMaximum = 256;
    result.update_history = true;
    if (owner > std::numeric_limits<uintptr_t>::max() - 0x30) {
        record_apply_failure(result, apply_failure_history_count_read, apply_mask_history_count_read, true);
        return;
    }

    LONG count = 0;
    if (!safe_read(reinterpret_cast<void*>(owner + 0x20), count)) {
        record_apply_failure(result, apply_failure_history_count_read, apply_mask_history_count_read, true);
        return;
    }
    result.history_count = count;
    result.history_owner = owner;
    if (count < 0 || count > kHistoryMaximum) {
        record_apply_failure(result, apply_failure_history_count_invalid, apply_mask_history_count_invalid, true);
        return;
    }
    // A zero-length history has no slot to read; a null vector is valid in
    // that case and should not turn an otherwise successful base write into a
    // diagnostic failure. Capture its value best-effort for the pre timing
    // snapshot, but never treat it as an entry source.
    if (count == 0) {
        safe_read(reinterpret_cast<void*>(owner + 0x28), result.history_vector);
        return;
    }

    uintptr_t vector = 0;
    if (!safe_read(reinterpret_cast<void*>(owner + 0x28), vector) || !vector) {
        record_apply_failure(result, apply_failure_history_vector_read, apply_mask_history_vector_read, true);
        return;
    }
    result.history_vector = vector;
    const SIZE_T slot_count = static_cast<SIZE_T>(count) + 1; // proven index i + 1
    if (slot_count > std::numeric_limits<SIZE_T>::max() / sizeof(uintptr_t)
        || vector > std::numeric_limits<uintptr_t>::max() - slot_count * sizeof(uintptr_t)
        || !valid_range(reinterpret_cast<void*>(vector), slot_count * sizeof(uintptr_t), false)) {
        record_apply_failure(result, apply_failure_history_vector_invalid, apply_mask_history_vector_invalid, true);
        return;
    }

    for (LONG i = 0; i < count; ++i) {
        const uintptr_t slot = vector + (static_cast<uintptr_t>(i) + 1) * sizeof(uintptr_t);
        uintptr_t entry = 0;
        if (!safe_read(reinterpret_cast<void*>(slot), entry) || !entry) {
            record_apply_failure(result, apply_failure_history_entry_invalid, apply_mask_history_entry_invalid, true);
            continue;
        }
        if (entry > std::numeric_limits<uintptr_t>::max() - 0x38) {
            record_apply_failure(result, apply_failure_history_entry_invalid, apply_mask_history_entry_invalid, true);
            continue;
        }
        const uintptr_t presence = entry + 0x10;
        const uintptr_t deltas = entry + 0x30;
        if ((presence & (alignof(LONG) - 1)) != 0
            || !valid_range(reinterpret_cast<void*>(presence), sizeof(LONG), true)
            || !valid_range(reinterpret_cast<void*>(deltas), sizeof(float) * 2, true)) {
            record_apply_failure(result, apply_failure_history_entry_invalid, apply_mask_history_entry_invalid, true);
            continue;
        }
        LONG prior_presence = 0;
        if (!safe_read(reinterpret_cast<void*>(presence), prior_presence)) {
            record_apply_failure(result, apply_failure_history_presence_read, apply_mask_history_presence_read, true);
            continue;
        }
        float before_deltas[2]{};
        if (!safe_read(reinterpret_cast<void*>(deltas), before_deltas)) {
            record_apply_failure(result, apply_failure_history_delta_read, apply_mask_history_delta_read, true);
            continue;
        }
        ++result.history_valid_entries;

        // Temporarily withdraw only the delta-component presence bits before
        // changing the non-atomic eight-byte payload. All unrelated presence
        // bits remain intact throughout this transaction.
        volatile LONG* const entry_presence = reinterpret_cast<volatile LONG*>(presence);
        InterlockedAnd(entry_presence, ~static_cast<LONG>(0x60));
        const auto restore_entry = [&] {
            if (!restore_history_deltas(reinterpret_cast<void*>(deltas), before_deltas)) return false;
            InterlockedAnd(entry_presence, ~static_cast<LONG>(0x60));
            InterlockedOr(entry_presence, prior_presence & 0x60);
            return true;
        };
        const auto handle_delta_failure = [&](ApplyFailureStage stage, ApplyFailureMask mask) {
            record_apply_failure(result, stage, mask, true);
            if (!restore_entry()) {
                // The original payload is not proven present, so leave only its
                // delta bits absent. Unrelated presence bits were never changed.
                InterlockedAnd(entry_presence, ~static_cast<LONG>(0x60));
                record_apply_failure(result, apply_failure_history_delta_restore, apply_mask_history_delta_restore, true);
            }
        };

        // This pair write explicitly requires all eight zero bytes. A failed
        // zero write or readback attempts a verified exact-byte restoration;
        // only a verified restoration republishes the original delta bits.
        const float zero_deltas[2] = {0.0f, 0.0f};
        if (!safe_write_history_deltas(reinterpret_cast<void*>(deltas), zero_deltas)) {
            handle_delta_failure(apply_failure_history_delta_write, apply_mask_history_delta_write);
            continue;
        }
        float after_deltas[2]{};
        if (!safe_read(reinterpret_cast<void*>(deltas), after_deltas)
            || std::memcmp(after_deltas, zero_deltas, sizeof(after_deltas)) != 0) {
            handle_delta_failure(apply_failure_history_delta_read, apply_mask_history_delta_read);
            continue;
        }

        // Publish both components only after the zero delta pair is complete
        // and verified. Never allocate or substitute a missing entry.
        InterlockedOr(entry_presence, 0x60);
        ++result.history_updated_entries;
        result.last_history_entry = entry;
        result.history_before.pitch = before_deltas[0];
        result.history_before.yaw = before_deltas[1];
        result.history_after.pitch = after_deltas[0];
        result.history_after.yaw = after_deltas[1];
    }
}

void apply_angles(void* command, const Snapshot& snapshot, TelemetryResult& result) {
    if (!command) {
        record_apply_failure(result, apply_failure_command_range, apply_mask_command_range);
        return;
    }

    const uintptr_t cmd = reinterpret_cast<uintptr_t>(command);
    if (cmd > std::numeric_limits<uintptr_t>::max() - 0x58) {
        record_apply_failure(result, apply_failure_command_range, apply_mask_command_range);
        return;
    }
    const uintptr_t command_presence = cmd + 0x20;
    if ((command_presence & (alignof(LONG) - 1)) != 0
        || !valid_range(reinterpret_cast<void*>(command_presence), sizeof(LONG), true)) {
        record_apply_failure(result, apply_failure_command_alignment, apply_mask_command_alignment);
        return;
    }
    result.update_cmd = true;
    result.cmd = cmd;

    // Both protobuf chains are optional and independent. Keep the public base
    // viewangles path while also testing Citadel's direct camera angles path.
    uintptr_t base = 0;
    if (!safe_read(reinterpret_cast<void*>(cmd + 0x48), base) || !base) {
        record_apply_failure(result, apply_failure_missing_base, apply_mask_missing_base);
    } else if (base > std::numeric_limits<uintptr_t>::max() - 0x40) {
        record_apply_failure(result, apply_failure_missing_base_angle, apply_mask_missing_base_angle);
    } else {
        const uintptr_t base_presence = base + 0x10;
        uintptr_t base_angle = 0;
        if ((base_presence & (alignof(LONG) - 1)) != 0
            || !valid_range(reinterpret_cast<void*>(base_presence), sizeof(LONG), true)
            || !safe_read(reinterpret_cast<void*>(base + 0x40), base_angle) || !base_angle) {
            record_apply_failure(result, apply_failure_missing_base_angle, apply_mask_missing_base_angle);
        } else {
            InterlockedOr(reinterpret_cast<volatile LONG*>(base_presence), 0x4);
            if (apply_qangle(command_presence, 0x1, base_angle, snapshot, true, result)) {
                apply_history_deltas(base, result);
            }
        }
    }

    uintptr_t camera_angle = 0;
    if (!safe_read(reinterpret_cast<void*>(cmd + 0x58), camera_angle) || !camera_angle) {
        record_apply_failure(result, apply_failure_missing_camera_angle, apply_mask_missing_camera_angle);
    } else {
        apply_qangle(command_presence, 0x4, camera_angle, snapshot, false, result);
    }
}

LONG pre_base_finalizer_state(void* command, const TelemetryResult& pre, QAngleValues& observed) {
    if (!pre.base_applied || !command) return 0;
    const uintptr_t cmd = reinterpret_cast<uintptr_t>(command);
    if (cmd > std::numeric_limits<uintptr_t>::max() - 0x58) return 0;
    uintptr_t base = 0;
    uintptr_t angle = 0;
    if (!safe_read(reinterpret_cast<void*>(cmd + 0x48), base) || !base
        || base > std::numeric_limits<uintptr_t>::max() - 0x40
        || !safe_read(reinterpret_cast<void*>(base + 0x40), angle) || !angle) return 0;
    uintptr_t presence = 0;
    uintptr_t values = 0;
    if (!resolve_qangle(angle, presence, values) || !safe_read(reinterpret_cast<void*>(values), observed)) return 0;
    return observed.pitch == pre.base_after.pitch && observed.yaw == pre.base_after.yaw ? 1 : 2;
}

struct PairTelemetryResult {
    bool mutated = false;
    LONG failure_count = 0;
    LONG failure_mask = 0;
    LONG failure_stage = pair_failure_none;
    uintptr_t command = 0;
    uintptr_t pointer = 0;
    float before[2]{};
    float target[2]{};
    float after[2]{};
};

void record_pair_failure(PairTelemetryResult& result, PairFailureStage stage, PairFailureMask mask) {
    ++result.failure_count;
    result.failure_mask |= mask;
    result.failure_stage = stage;
}

void commit_pair_telemetry(const PairTelemetryResult& result) {
    // The original helper runs before this lock is taken. Readers observe one
    // complete call record, including the post-helper pair, under the seqlock.
    lock_telemetry();
    ++bluelock_shared_state.pair_invocation_count;
    bluelock_shared_state.pair_thread_id = static_cast<LONG>(GetCurrentThreadId());
    InterlockedExchangePointer(reinterpret_cast<PVOID volatile*>(&bluelock_shared_state.pair_last_command), reinterpret_cast<void*>(result.command));
    InterlockedExchangePointer(reinterpret_cast<PVOID volatile*>(&bluelock_shared_state.pair_last_pointer), reinterpret_cast<void*>(result.pointer));
    bluelock_shared_state.pair_before_pitch = result.before[0];
    bluelock_shared_state.pair_before_yaw = result.before[1];
    bluelock_shared_state.pair_target_pitch = result.target[0];
    bluelock_shared_state.pair_target_yaw = result.target[1];
    bluelock_shared_state.pair_after_pitch = result.after[0];
    bluelock_shared_state.pair_after_yaw = result.after[1];
    if (result.mutated) ++bluelock_shared_state.pair_mutation_count;
    if (result.failure_count != 0) {
        bluelock_shared_state.pair_failure_count += result.failure_count;
        bluelock_shared_state.pair_failure_mask |= result.failure_mask;
        bluelock_shared_state.pair_failure_stage = result.failure_stage;
    }
    unlock_telemetry();
}

extern "C" void __fastcall pair_wrapper(void* command, float* pair) {
    InterlockedIncrement(&g_in_flight);
    PairTelemetryResult result{};
    result.command = reinterpret_cast<uintptr_t>(command);
    result.pointer = reinterpret_cast<uintptr_t>(pair);
    Snapshot snapshot{};
    bool pair_valid = false;

    if (InterlockedCompareExchange(&g_detaching, 0, 0) == 0) {
        if (!read_snapshot(snapshot)) {
            record_pair_failure(result, pair_failure_snapshot, pair_mask_snapshot);
        } else if (snapshot.enabled != 0) {
            if (!std::isfinite(snapshot.pitch) || !std::isfinite(snapshot.yaw)) {
                record_pair_failure(result, pair_failure_snapshot_nonfinite, pair_mask_snapshot_nonfinite);
            } else if (!pair || (reinterpret_cast<uintptr_t>(pair) & (alignof(float) - 1)) != 0
                       || !valid_range(pair, sizeof(float) * 2, true)) {
                // One range query covers both floats. The third local float at
                // +8 is intentionally neither read nor written by this probe.
                record_pair_failure(result, pair_failure_range, pair_mask_range);
            } else {
                pair_valid = true;
                result.before[0] = pair[0]; result.before[1] = pair[1];
                result.target[0] = snapshot.pitch; result.target[1] = snapshot.yaw;
                pair[0] = snapshot.pitch; pair[1] = snapshot.yaw;
                result.mutated = true;
            }
        }
    }

    PairHelperFn original = g_original;
    if (original) original(command, pair);

    if (pair_valid) {
        result.after[0] = pair[0]; result.after[1] = pair[1];
        if (!std::isfinite(result.after[0]) || !std::isfinite(result.after[1])) {
            record_pair_failure(result, pair_failure_original_nonfinite, pair_mask_original_nonfinite);
        }
    }
    commit_pair_telemetry(result);
    InterlockedDecrement(&g_in_flight);
}

class SuspendedThreads {
public:
    bool suspend_others() {
        const DWORD self = GetCurrentThreadId();
        const DWORD pid = GetCurrentProcessId();
        std::vector<DWORD> thread_ids;
        HANDLE snapshot = CreateToolhelp32Snapshot(TH32CS_SNAPTHREAD, 0);
        if (snapshot == INVALID_HANDLE_VALUE) return false;
        THREADENTRY32 entry{};
        entry.dwSize = sizeof(entry);
        BOOL ok = Thread32First(snapshot, &entry);
        while (ok) {
            if (entry.th32OwnerProcessID == pid && entry.th32ThreadID != self) thread_ids.push_back(entry.th32ThreadID);
            ok = Thread32Next(snapshot, &entry);
        }
        CloseHandle(snapshot);

        // All handles must be acquired before the first suspension. Reserve the
        // complete handle capacity now so the suspend loop cannot allocate.
        threads_.reserve(thread_ids.size());
        for (DWORD thread_id : thread_ids) {
            HANDLE thread = OpenThread(THREAD_SUSPEND_RESUME, FALSE, thread_id);
            if (!thread) {
                const DWORD error = GetLastError();
                // A thread enumerated above may have exited. ERROR_INVALID_PARAMETER
                // is tolerated only after a fresh snapshot proves it is gone.
                if (error == ERROR_INVALID_PARAMETER && !thread_still_owned(pid, thread_id)) continue;
                close_all();
                SetLastError(error);
                return false;
            }
            threads_.push_back(thread);
        }

        // Do not allocate or otherwise mutate the vector after this point.
        for (HANDLE thread : threads_) {
            if (SuspendThread(thread) == static_cast<DWORD>(-1)) {
                resume();
                return false;
            }
            ++suspended_count_;
        }
        return true;
    }

    ~SuspendedThreads() { resume(); }
    void resume() {
        for (size_t i = 0; i != suspended_count_; ++i) ResumeThread(threads_[i]);
        suspended_count_ = 0;
        close_all();
    }
private:
    static bool thread_still_owned(DWORD pid, DWORD thread_id) {
        HANDLE snapshot = CreateToolhelp32Snapshot(TH32CS_SNAPTHREAD, 0);
        if (snapshot == INVALID_HANDLE_VALUE) return true;
        THREADENTRY32 entry{};
        entry.dwSize = sizeof(entry);
        BOOL ok = Thread32First(snapshot, &entry);
        while (ok) {
            if (entry.th32OwnerProcessID == pid && entry.th32ThreadID == thread_id) {
                CloseHandle(snapshot);
                return true;
            }
            ok = Thread32Next(snapshot, &entry);
        }
        CloseHandle(snapshot);
        return false;
    }

    void close_all() {
        for (HANDLE thread : threads_) CloseHandle(thread);
        threads_.clear();
    }

    std::vector<HANDLE> threads_;
    size_t suspended_count_ = 0;
};

void free_relay() {
    if (g_relay) VirtualFree(g_relay, 0, MEM_RELEASE);
    g_relay = nullptr;
}

void* allocate_relay_near(BYTE* callsite) {
    SYSTEM_INFO si{};
    GetSystemInfo(&si);
    const uintptr_t granularity = si.dwAllocationGranularity;
    const uintptr_t origin = reinterpret_cast<uintptr_t>(callsite) & ~(granularity - 1);
    const uintptr_t max_delta = 0x7FFF0000ull;
    for (uintptr_t delta = 0; delta <= max_delta; delta += granularity) {
        uintptr_t candidates[2] = {origin + delta, origin >= delta ? origin - delta : 0};
        for (uintptr_t candidate : candidates) {
            if (!candidate) continue;
            void* relay = VirtualAlloc(reinterpret_cast<void*>(candidate), kRelaySize, MEM_RESERVE | MEM_COMMIT, PAGE_EXECUTE_READWRITE);
            if (!relay) continue;
            const int64_t rel = reinterpret_cast<int64_t>(relay) - (reinterpret_cast<int64_t>(callsite) + 5);
            if (rel >= INT32_MIN && rel <= INT32_MAX) return relay;
            VirtualFree(relay, 0, MEM_RELEASE);
        }
    }
    return nullptr;
}

bool replace_call(const BYTE (&expected)[5], const BYTE (&bytes)[5], Status mismatch_status, bool abort_if_detaching = false) {
    // A suspended finalizer can own g_telemetry_lock. Record outcomes locally
    // while peers are paused, then publish only after this scope resumes them.
    // Do not add any telemetry call inside this scope.
    bool replaced = false;
    bool publish_failure = false;
    bool publish_error = false;
    Status failure_status = status_suspend_failed;
    DWORD failure_error = ERROR_SUCCESS;
    {
        SuspendedThreads suspended;
        if (!suspended.suspend_others()) {
            publish_failure = true;
            failure_status = status_suspend_failed;
            failure_error = GetLastError();
        } else if (abort_if_detaching && InterlockedCompareExchange(&g_detaching, 0, 0) != 0) {
            // Shutdown won the race. The call site remains unchanged and no
            // lifecycle state needs publishing.
        } else {
            BYTE observed[5]{};
            if (!safe_read(g_callsite, observed) || std::memcmp(observed, expected, sizeof(expected)) != 0) {
                publish_failure = true;
                failure_status = mismatch_status;
                failure_error = ERROR_INVALID_DATA;
            } else {
                DWORD old_protect = 0;
                if (!VirtualProtect(g_callsite, sizeof(bytes), PAGE_EXECUTE_READWRITE, &old_protect)) {
                    publish_failure = true;
                    failure_status = status_protect_failed;
                    failure_error = GetLastError();
                } else {
                    std::memcpy(g_callsite, bytes, sizeof(bytes));
                    FlushInstructionCache(GetCurrentProcess(), g_callsite, sizeof(bytes));
                    replaced = true;
                    DWORD ignored = 0;
                    if (!VirtualProtect(g_callsite, sizeof(bytes), old_protect, &ignored)) {
                        // The call is live, so installation/restore must retain
                        // its relay. Publish this diagnostic after all peers run.
                        publish_error = true;
                        failure_error = GetLastError();
                    }
                }
            }
        }
    }
    if (publish_failure) {
        set_failure(failure_status, failure_error);
        return false;
    }
    if (publish_error) set_error(failure_error);
    return replaced;
}

void sample_integrity() {
    if (InterlockedCompareExchange(&g_installed, 0, 0) == 0 || !g_callsite || !g_relay) return;
    BYTE observed_call[5]{}, observed_relay[kRelaySize]{}, expected_call[5] = {0xE9};
    const int64_t rel64 = reinterpret_cast<int64_t>(g_relay) - (reinterpret_cast<int64_t>(g_callsite) + 5);
    if (rel64 < INT32_MIN || rel64 > INT32_MAX) return;
    const int32_t rel32 = static_cast<int32_t>(rel64);
    std::memcpy(expected_call + 1, &rel32, sizeof(rel32));
    const BYTE expected_relay_head[6] = {0xFF, 0x25, 0, 0, 0, 0};
    const uintptr_t expected_target = reinterpret_cast<uintptr_t>(&bluelock_sample_trampoline);
    BYTE expected_relay[kRelaySize]{};
    std::memcpy(expected_relay, expected_relay_head, sizeof(expected_relay_head));
    std::memcpy(expected_relay + sizeof(expected_relay_head), &expected_target, sizeof(expected_target));
    int32_t observed_rel32 = 0;
    uintptr_t decoded_target = 0; void* resume = nullptr;
    const bool call_read = safe_read(g_callsite, observed_call);
    // Decode the relay address only from the displacement observed in the E9
    // callsite bytes. Never derive this diagnostic from the relay's FF25 target.
    if (call_read && observed_call[0] == 0xE9) std::memcpy(&observed_rel32, observed_call + 1, sizeof(observed_rel32));
    const uintptr_t decoded_relay_address = call_read && observed_call[0] == 0xE9
        ? reinterpret_cast<uintptr_t>(g_callsite + 5 + observed_rel32) : 0;
    const bool relay_read = safe_read(g_relay, observed_relay);
    const bool resume_read = safe_read(&bluelock_sample_resume, resume);
    const bool decoded_read = relay_read && safe_read(g_relay + 6, decoded_target);
    const bool call_valid = call_read && std::memcmp(observed_call, expected_call, 5) == 0
        && decoded_relay_address == reinterpret_cast<uintptr_t>(g_relay);
    const bool relay_valid = relay_read && std::memcmp(observed_relay, expected_relay, kRelaySize) == 0;
    const bool target_valid = decoded_read && decoded_target == expected_target;
    HMODULE client = GetModuleHandleW(L"client.dll");
    const uintptr_t expected_resume = client ? reinterpret_cast<uintptr_t>(reinterpret_cast<BYTE*>(client) + kResumeRva) : 0;
    const bool resume_valid = resume_read && reinterpret_cast<uintptr_t>(resume) == expected_resume;
    LONG flags = (call_valid ? 1 : 0) | (relay_valid ? 2 : 0) | (target_valid ? 4 : 0) | (resume_valid ? 8 : 0);
    LONG error = !call_read || !relay_read || !resume_read || (relay_read && !decoded_read) ? 1 : !call_valid ? 2 : !relay_valid ? 3 : !target_valid ? 4 : !resume_valid ? 5 : 0;
    const bool all_valid = flags == 15;
    lock_telemetry();
    ++bluelock_shared_state.integrity_checks;
    if (all_valid) ++bluelock_shared_state.integrity_ok; else ++bluelock_shared_state.integrity_failures;
    InterlockedExchangePointer(reinterpret_cast<PVOID volatile*>(&bluelock_shared_state.integrity_callsite), g_callsite);
    InterlockedExchangePointer(reinterpret_cast<PVOID volatile*>(&bluelock_shared_state.integrity_relay), g_relay);
    std::memcpy(const_cast<BYTE*>(bluelock_shared_state.integrity_observed_call), observed_call, 5);
    std::memcpy(const_cast<BYTE*>(bluelock_shared_state.integrity_expected_call), expected_call, 5);
    // integrity_decoded_relay is the address decoded from observed callsite E9
    // bytes; integrity_expected_relay is the expected relay allocation address.
    // decoded_target remains the separate address embedded in the observed FF25.
    InterlockedExchangePointer(reinterpret_cast<PVOID volatile*>(&bluelock_shared_state.integrity_decoded_relay), reinterpret_cast<void*>(decoded_relay_address));
    InterlockedExchangePointer(reinterpret_cast<PVOID volatile*>(&bluelock_shared_state.integrity_expected_relay), g_relay);
    std::memcpy(const_cast<BYTE*>(bluelock_shared_state.integrity_observed_relay), observed_relay, kRelaySize);
    InterlockedExchangePointer(reinterpret_cast<PVOID volatile*>(&bluelock_shared_state.integrity_expected_trampoline), reinterpret_cast<void*>(expected_target));
    bluelock_shared_state.integrity_flags = flags; bluelock_shared_state.integrity_error = error; bluelock_shared_state.integrity_stage = all_valid ? 0 : 1;
    unlock_telemetry();
}

bool patch_call() {
    HMODULE client = GetModuleHandleW(L"client.dll");
    if (!client) { set_failure(status_client_missing, ERROR_MOD_NOT_FOUND); return false; }
    g_callsite = reinterpret_cast<BYTE*>(client) + kCallRva;
    BYTE observed[sizeof(kOriginalCall)]{};
    if (!safe_read(g_callsite, observed) || std::memcmp(observed, kOriginalCall, sizeof(observed)) != 0) { set_failure(status_call_mismatch, ERROR_BAD_EXE_FORMAT); return false; }
    bluelock_sample_resume = reinterpret_cast<void*>(reinterpret_cast<BYTE*>(client) + kResumeRva);
    g_relay = reinterpret_cast<BYTE*>(allocate_relay_near(g_callsite));
    if (!g_relay) { set_failure(status_relay_failed); return false; }
    // FF 25 [RIP+0] followed by the absolute target preserves all GPRs and flags.
    const BYTE relay_jump[6] = {0xFF, 0x25, 0x00, 0x00, 0x00, 0x00};
    std::memcpy(g_relay, relay_jump, sizeof(relay_jump));
    const uintptr_t wrapper = reinterpret_cast<uintptr_t>(&bluelock_sample_trampoline);
    std::memcpy(g_relay + sizeof(relay_jump), &wrapper, sizeof(wrapper));
    FlushInstructionCache(GetCurrentProcess(), g_relay, kRelaySize);
    const int64_t rel64 = reinterpret_cast<int64_t>(g_relay) - (reinterpret_cast<int64_t>(g_callsite) + 5);
    if (rel64 < INT32_MIN || rel64 > INT32_MAX) { free_relay(); set_failure(status_relay_failed, ERROR_ARITHMETIC_OVERFLOW); return false; }
    BYTE patch[5] = {0xE9};
    const int32_t rel32 = static_cast<int32_t>(rel64);
    std::memcpy(patch + 1, &rel32, sizeof(rel32));
    // Check immediately before entering the suspended-thread patch section;
    // replace_call repeats it after suspension to close this race with shutdown.
    if (InterlockedCompareExchange(&g_detaching, 0, 0) != 0 || !replace_call(kOriginalCall, patch, status_call_mismatch, true)) {
        free_relay();
        bluelock_sample_resume = nullptr;
        return false;
    }
    InterlockedExchange(&g_installed, 1);
    set_status(status_installed);
    sample_integrity();
    return true;
}

DWORD WINAPI install_thread(void*) {
    InterlockedExchange(&g_installing, 1);
    for (unsigned i = 0; i != 300 && !GetModuleHandleW(L"client.dll"); ++i) {
        if (InterlockedCompareExchange(&g_detaching, 0, 0) != 0) {
            InterlockedExchange(&g_installing, 0);
            return 0;
        }
        Sleep(100);
    }
    if (InterlockedCompareExchange(&g_detaching, 0, 0) == 0) {
        patch_call();
        while (InterlockedCompareExchange(&g_detaching, 0, 0) == 0) {
            Sleep(250);
            if (InterlockedCompareExchange(&g_installed, 0, 0) != 0) sample_integrity();
        }
    }
    InterlockedExchange(&g_installing, 0);
    return 0;
}
} // namespace

// This is deliberately separate from SharedState: its exact 16 raw bytes are
// a mapped-image identity and must not alter the shared-state layout.
extern "C" __declspec(dllexport) const uint64_t bluelock_build_identity[2] = {
    static_cast<uint64_t>(BLUELOCK_BUILD_ID_LO), static_cast<uint64_t>(BLUELOCK_BUILD_ID_HI)
};

extern "C" __declspec(dllexport) volatile SharedState bluelock_shared_state = {
    kMagic, kVersion, 0, 0, {{0, 0.0f, 0.0f}, {0, 0.0f, 0.0f}}, status_waiting, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0.0f, 0.0f, 0.0f, 0.0f, 0.0f, 0.0f, 0.0f, 0.0f, 0, apply_failure_none,
    0, 0, 0, 0, 0, 0.0f, 0.0f, 0.0f, 0.0f,
    0, 0, 0, 0, 0, 0, 0, 0.0f, 0.0f, 0.0f, 0.0f, 0.0f, 0.0f, 0, 0, 0, 0, 0, 0, 0
};

extern "C" __declspec(dllexport) SharedState* bluelock_get_shared_state() {
    return const_cast<SharedState*>(&bluelock_shared_state);
}

// Explicit shutdown. The detaching flag closes the install race and restoration
// prevents new trampoline entries. The relay and resume target are process-lifetime
// storage: a peer suspended in the relay/trampoline before restoration may resume
// after the first trampoline increment, so g_in_flight cannot prove those targets
// are no longer needed. This DLL is never unloaded with FreeLibrary.
extern "C" __declspec(dllexport) BOOL WINAPI bluelock_shutdown() {
    InterlockedExchange(&g_detaching, 1);
    bluelock_shared_state.slots[0].enabled = 0;
    bluelock_shared_state.slots[1].enabled = 0;
    while (InterlockedCompareExchange(&g_installing, 0, 0) != 0) Sleep(1);
    if (InterlockedCompareExchange(&g_installed, 0, 0) != 0 && g_callsite && g_relay) {
        const int64_t rel64 = reinterpret_cast<int64_t>(g_relay) - (reinterpret_cast<int64_t>(g_callsite) + 5);
        BYTE expected[5] = {0xE9};
        const int32_t rel32 = static_cast<int32_t>(rel64);
        std::memcpy(expected + 1, &rel32, sizeof(rel32));
        if (!replace_call(expected, kOriginalCall, status_restore_mismatch)) return FALSE;
        InterlockedExchange(&g_installed, 0);
    }
    // Do not wait on g_in_flight or retire either target here. A suspended peer
    // can have its RIP in the relay/trampoline before the trampoline's first
    // increment executes; after resume it must still reach valid code. The
    // process-lifetime DLL deliberately retains both allocations/pointers.
    set_status(status_shutdown);
    return TRUE;
}

BOOL WINAPI DllMain(HINSTANCE instance, DWORD reason, LPVOID) {
    if (reason == DLL_PROCESS_ATTACH) {
        DisableThreadLibraryCalls(instance);
        // Claim the installer lifecycle before creating the thread so shutdown
        // cannot observe an idle flag and return before this thread starts.
        InterlockedExchange(&g_installing, 1);
        HANDLE thread = CreateThread(nullptr, 0, install_thread, nullptr, 0, nullptr);
        if (thread) CloseHandle(thread);
        else InterlockedExchange(&g_installing, 0);
    } else if (reason == DLL_PROCESS_DETACH) {
        // Loader lock / process teardown: never patch, restore, or free here.
        InterlockedExchange(&g_detaching, 1);
        bluelock_shared_state.slots[0].enabled = 0;
        bluelock_shared_state.slots[1].enabled = 0;
    }
    return TRUE;
}
