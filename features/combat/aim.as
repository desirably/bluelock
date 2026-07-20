namespace deadlock_aim {

const int HG_HEAD    = 0;
const int HG_NECK    = 1;
const int HG_CHEST   = 2;
const int HG_STOMACH = 3;
const int HG_PELVIS  = 4;
const int HG_ARM_R   = 5;
const int HG_ARM_L   = 6;
const int HG_LEG_R   = 7;
const int HG_LEG_L   = 8;
const int HG_COUNT   = 9;

float g_cur_yaw    = 0.0f;
float g_cur_pitch  = 0.0f;
bool  g_has_angles = false;
uint64 g_last_target     = 0;
uint64 g_target_switch_t = 0;
uint64 g_last_debug_ms   = 0;
uint64 g_last_silent_writer_debug_ms = 0;
int g_last_debug_state   = -1;

// Cached locations of the RIP-relative globals used by the active CUserCmd path.
uint64 g_cusercmd_global_slot = 0;
uint64 g_cusercmd_tick_global_slot = 0;
uint64 g_cusercmd_client_base = 0;

mutex_t g_silent_mtx = create_mutex();
bool   g_silent_active = false;
float  g_silent_pitch  = 0.0f;
float  g_silent_yaw    = 0.0f;
uint64 g_silent_local_controller = 0;

void publish_silent(bool active, float pitch, float yaw, uint64 local_controller) {
    g_silent_mtx.lock();
    g_silent_active = active;
    g_silent_pitch  = pitch;
    g_silent_yaw    = yaw;
    g_silent_local_controller = local_controller;
    g_silent_mtx.unlock();
    deadlock_aim_hook::write_shared(active, pitch, yaw);
}

// Keep these caches across inactive frames. They are reset only when client.dll moves.
void reset_cusercmd_resolver() {
    g_cusercmd_global_slot = 0;
    g_cusercmd_tick_global_slot = 0;
    g_cusercmd_client_base = 0;
}

bool silent_target_range(uint64 address, uint64 size) {
    if (address == 0 || size == 0) return false;
    uint64 last = size - 1;
    uint64 end = address + last;
    if (end < address) return false;
    return globals::process.proc.is_valid_address(address)
        && globals::process.proc.is_valid_address(end);
}

bool silent_target_u64(uint64 address) {
    return silent_target_range(address, 8);
}

bool silent_add(uint64 address, uint64 offset, uint64 &out result) {
    result = 0;
    if (address == 0) return false;
    result = address + offset;
    return result >= address;
}

bool silent_ru64(uint64 address, uint64 &out value) {
    value = 0;
    if (!silent_target_u64(address)) return false;
    value = globals::process.proc.ru64(address);
    return true;
}

bool silent_ri32(uint64 address, int32 &out value) {
    value = 0;
    if (!silent_target_range(address, 4)) return false;
    value = globals::process.proc.r32(address);
    return true;
}

bool resolve_rip_global_slot(const string &in pattern, uint64 disp_offset, uint64 next_ip_offset, uint64 &out global_slot) {
    global_slot = 0;
    uint64 client_base = globals::client_base;
    if (client_base == 0 || globals::client_size == 0 || !silent_target_range(client_base, globals::client_size)) return false;

    uint64 hit = globals::process.proc.find_code_pattern(client_base, globals::client_size, pattern);
    uint64 disp_addr = 0;
    if (hit == 0 || !silent_add(hit, disp_offset, disp_addr)) return false;

    int32 disp = 0;
    if (!silent_ri32(disp_addr, disp) || disp == 0) return false;
    uint64 next_ip = 0;
    if (!silent_add(hit, next_ip_offset, next_ip)) return false;
    if (disp >= 0) {
        uint64 positive = uint64(disp);
        global_slot = next_ip + positive;
        if (global_slot < next_ip) return false;
    } else {
        uint64 negative = uint64(-(disp + 1)) + 1;
        if (next_ip < negative) return false;
        global_slot = next_ip - negative;
    }
    return silent_target_u64(global_slot);
}

bool resolve_cusercmd_global_slots() {
    uint64 client_base = globals::client_base;
    if (client_base == 0 || globals::client_size == 0) return false;

    if (g_cusercmd_client_base != client_base) {
        reset_cusercmd_resolver();
        g_cusercmd_client_base = client_base;
    }

    if (g_cusercmd_global_slot == 0 && !resolve_rip_global_slot(
            "48 8B 0D ? ? ? ? E8 ? ? ? ? 48 8B CF 48 8B F0", 3, 7, g_cusercmd_global_slot))
        return false;
    if (g_cusercmd_tick_global_slot == 0 && !resolve_rip_global_slot(
            "48 83 EC ? 4C 8B 0D ? ? ? ? 4C 8B DA", 7, 11, g_cusercmd_tick_global_slot))
        return false;
    return true;
}

bool resolve_cusercmd_holder_index(uint64 local_controller, uint64 &out resolver_output, uint64 &out holder_index) {
    resolver_output = 0;
    holder_index = 0;

    uint64 key_addr = 0;
    uint64 key = 0;
    uint64 root = 0;
    uint64 table = 0;
    if (local_controller == 0 || !silent_add(local_controller, 0x10, key_addr)
        || !silent_ru64(key_addr, key) || key == 0
        || !silent_ru64(g_cusercmd_tick_global_slot, root) || root == 0
        || !silent_add(root, 0x10, table))
        return false;

    for (uint64 group_offset = 0; group_offset < 0x4000; group_offset += 0x200) {
        uint64 slot = group_offset / 0x200;
        uint64 primary_slot = 0;
        uint64 primary_base = 0;
        if (!silent_add(table, slot * 8, primary_slot) || !silent_ru64(primary_slot, primary_base)) return false;

        uint64 base = primary_base;
        bool primary_was_null = primary_base == 0;
        bool secondary = false;
        if (base == 0 || key < base || key - base >= 0xE000) {
            if (!silent_add(primary_slot, 0x100, primary_slot) || !silent_ru64(primary_slot, base)) return false;
            if (base == 0) {
                if (primary_was_null) return false;
                continue;
            }
            secondary = true;
        }
        if (key < base || key - base >= 0xE000) continue;

        uint64 delta = key - base;
        uint64 result = group_offset + (secondary ? 0x4000 : 0) + delta / 0x70;
        if (result == 0 || result > 0x7FFF) return false;
        resolver_output = result;
        holder_index = result - 1;
        return true;
    }
    return false;
}

void silent_stop() { publish_silent(false, 0.0f, 0.0f, 0); }

void debug_silent_writer(const string &in msg) {
    if (!debug_enabled()) return;
    uint64 now = get_tickcount64();
    if (now - g_last_silent_writer_debug_ms < 1000) return;
    g_last_silent_writer_debug_ms = now;
    log_console("[aim.writer] " + msg);
}

void silent_writer_tick(int cb_id, int data_index) {
    if (!process::is_alive(globals::process.proc)) {
        debug_silent_writer("stage=resolve_failed no_process cb=" + cb_id + " resolver_output=0 holder_index=0");
        return;
    }
    if (globals::client_base == 0) {
        debug_silent_writer("stage=resolve_failed client_base=0 cb=" + cb_id + " resolver_output=0 holder_index=0");
        return;
    }

    deadlock_aim_hook::debug_status();

    g_silent_mtx.lock_shared();
    bool active = g_silent_active;
    float pitch = g_silent_pitch;
    float yaw = g_silent_yaw;
    uint64 local_controller = g_silent_local_controller;
    g_silent_mtx.unlock_shared();
    if (!active) return;

    // ABI v10 is observation-only for this experiment. Keep the historical
    // resolver/write path below for archival reference, but make it unreachable.
    debug_silent_writer("external_qangle_fallback=disabled_observation_only");
    return;

    // An older hooked companion can still execute its wrapper. Never resume
    // external silent writes against it; exit Deadlock, promote v4, and restart.
    if (deadlock_aim_hook::suppresses_fallback()) return;

    uint64 resolver_output = 0;
    uint64 holder_index = 0;
    if (!resolve_cusercmd_global_slots() || !resolve_cusercmd_holder_index(local_controller, resolver_output, holder_index)) {
        debug_silent_writer("stage=resolver client=" + formatUInt(globals::client_base, "0H", 16) + " local_controller=" + formatUInt(local_controller, "0H", 16) + " resolver_output=" + resolver_output + " holder_index=" + holder_index);
        return;
    }

    uint64 holder_array = 0;
    if (!silent_ru64(g_cusercmd_global_slot, holder_array) || holder_array == 0) {
        debug_silent_writer("stage=holder_array slot=" + formatUInt(g_cusercmd_global_slot, "0H", 16) + " holder_array=" + formatUInt(holder_array, "0H", 16) + " resolver_output=" + resolver_output + " holder_index=" + holder_index);
        return;
    }

    uint64 holder_slot = 0;
    uint64 holder = 0;
    if (holder_index > 0x1FFFFFFFFFFFFFFF || !silent_add(holder_array, holder_index * 8, holder_slot)
        || !silent_ru64(holder_slot, holder) || holder == 0) {
        debug_silent_writer("stage=holder holder_array=" + formatUInt(holder_array, "0H", 16) + " holder_slot=" + formatUInt(holder_slot, "0H", 16) + " holder=" + formatUInt(holder, "0H", 16) + " resolver_output=" + resolver_output + " holder_index=" + holder_index);
        return;
    }

    uint64 sequence_addr = 0;
    int32 sequence_a = 0;
    if (!silent_add(holder, 0x6270, sequence_addr) || !silent_ri32(sequence_addr, sequence_a) || sequence_a <= 0) {
        debug_silent_writer("stage=sequence holder=" + formatUInt(holder, "0H", 16) + " sequence_addr=" + formatUInt(sequence_addr, "0H", 16) + " sequence=" + sequence_a + " resolver_output=" + resolver_output + " holder_index=" + holder_index);
        return;
    }

    uint64 ring_index = uint64(sequence_a) % 150;
    uint64 cusercmd = 0;
    if (!silent_add(holder, ring_index * 0xA8, cusercmd) || !silent_target_range(cusercmd, 0x0C)) {
        debug_silent_writer("stage=entry holder=" + formatUInt(holder, "0H", 16) + " sequence=" + sequence_a + " ring_index=" + ring_index + " entry=" + formatUInt(cusercmd, "0H", 16) + " resolver_output=" + resolver_output + " holder_index=" + holder_index);
        return;
    }

    uint64 entry_sequence_addr = 0;
    int32 entry_sequence = 0;
    int32 sequence_b = 0;
    if (!silent_add(cusercmd, 0x08, entry_sequence_addr) || !silent_ri32(entry_sequence_addr, entry_sequence)
        || entry_sequence != sequence_a || !silent_ri32(sequence_addr, sequence_b) || sequence_b != sequence_a) {
        debug_silent_writer("stage=entry holder=" + formatUInt(holder, "0H", 16) + " sequence=" + sequence_a + " sequence_after=" + sequence_b + " ring_index=" + ring_index + " entry=" + formatUInt(cusercmd, "0H", 16) + " entry_sequence=" + entry_sequence + " resolver_output=" + resolver_output + " holder_index=" + holder_index);
        return;
    }

    uint64 citadel = 0;
    uint64 base_slot = 0;
    uint64 base = 0;
    if (!silent_add(cusercmd, 0x10, citadel) || !silent_add(citadel, 0x38, base_slot)
        || !silent_ru64(base_slot, base) || base == 0) {
        debug_silent_writer("stage=base holder=" + formatUInt(holder, "0H", 16) + " sequence=" + sequence_a + " ring_index=" + ring_index + " entry=" + formatUInt(cusercmd, "0H", 16) + " cusercmd=" + formatUInt(cusercmd, "0H", 16) + " base=" + formatUInt(base, "0H", 16) + " resolver_output=" + resolver_output + " holder_index=" + holder_index);
        return;
    }

    uint64 qangle_slot = 0;
    uint64 qangle = 0;
    uint64 qangle_addr = 0;
    if (!silent_add(base, 0x40, qangle_slot) || !silent_ru64(qangle_slot, qangle) || qangle == 0
        || !silent_add(qangle, 0x18, qangle_addr) || !silent_target_range(qangle_addr, 12)) {
        debug_silent_writer("stage=qangle holder=" + formatUInt(holder, "0H", 16) + " sequence=" + sequence_a + " ring_index=" + ring_index + " entry=" + formatUInt(cusercmd, "0H", 16) + " cusercmd=" + formatUInt(cusercmd, "0H", 16) + " base=" + formatUInt(base, "0H", 16) + " qangle=" + formatUInt(qangle, "0H", 16) + " resolver_output=" + resolver_output + " holder_index=" + holder_index);
        return;
    }

    array<uint8> payload(12);
    uint pitch_bits = float_to_bits(pitch);
    uint yaw_bits = float_to_bits(yaw);
    uint roll_bits = float_to_bits(0.0f);
    payload[0]  = uint8(pitch_bits & 0xFF);
    payload[1]  = uint8((pitch_bits >> 8) & 0xFF);
    payload[2]  = uint8((pitch_bits >> 16) & 0xFF);
    payload[3]  = uint8((pitch_bits >> 24) & 0xFF);
    payload[4]  = uint8(yaw_bits & 0xFF);
    payload[5]  = uint8((yaw_bits >> 8) & 0xFF);
    payload[6]  = uint8((yaw_bits >> 16) & 0xFF);
    payload[7]  = uint8((yaw_bits >> 24) & 0xFF);
    payload[8]  = uint8(roll_bits & 0xFF);
    payload[9]  = uint8((roll_bits >> 8) & 0xFF);
    payload[10] = uint8((roll_bits >> 16) & 0xFF);
    payload[11] = uint8((roll_bits >> 24) & 0xFF);

    int32 sequence_before_write = 0;
    int32 entry_sequence_before_write = 0;
    if (!silent_ri32(sequence_addr, sequence_before_write) || !silent_ri32(entry_sequence_addr, entry_sequence_before_write)
        || sequence_before_write != sequence_a || entry_sequence_before_write != sequence_a) {
        debug_silent_writer("stage=unstable_before holder=" + formatUInt(holder, "0H", 16) + " sequence=" + sequence_a + " sequence_before=" + sequence_before_write + " entry_sequence_before=" + entry_sequence_before_write + " resolver_output=" + resolver_output + " holder_index=" + holder_index);
        return;
    }

    bool wrote_qangle = globals::process.proc.wvm(qangle_addr, payload);
    int32 sequence_after_write = 0;
    int32 entry_sequence_after_write = 0;
    bool stable_after = silent_ri32(sequence_addr, sequence_after_write) && silent_ri32(entry_sequence_addr, entry_sequence_after_write)
        && sequence_after_write == sequence_a && entry_sequence_after_write == sequence_a;
    if (!stable_after) wrote_qangle = false;

    debug_silent_writer("stage=qangle holder_array=" + formatUInt(holder_array, "0H", 16) + " holder=" + formatUInt(holder, "0H", 16) + " sequence=" + sequence_a + " ring_index=" + ring_index + " entry=" + formatUInt(cusercmd, "0H", 16) + " cusercmd=" + formatUInt(cusercmd, "0H", 16) + " base=" + formatUInt(base, "0H", 16) + " qangle=" + formatUInt(qangle, "0H", 16) + " resolver_output=" + resolver_output + " holder_index=" + holder_index + " pitch=" + formatFloat(pitch, "", 0, 2) + " yaw=" + formatFloat(yaw, "", 0, 2) + " wrote_qangle=" + (wrote_qangle ? "1" : "0") + " stable_after=" + (stable_after ? "1" : "0"));
}
bool debug_enabled() {
    return gui::config::misc::debug_logger !is null && gui::config::misc::debug_logger.get();
}

void debug_state(int state, const string &in msg) {
    if (!debug_enabled()) return;
    if (state == g_last_debug_state) return;
    g_last_debug_state = state;
    log_console("[aim] " + msg);
}

void debug_heartbeat(const string &in msg) {
    if (!debug_enabled()) return;
    uint64 now = get_tickcount64();
    if (now - g_last_debug_ms < 1000) return;
    g_last_debug_ms = now;
    log_console("[aim] " + msg);
}

int hg_to_slot(int hg) {
    if (hg == HG_HEAD)    return deadlock_esp::SLOT_HEAD;
    if (hg == HG_NECK)    return deadlock_esp::SLOT_NECK;
    if (hg == HG_CHEST)   return deadlock_esp::SLOT_SPINE_3;
    if (hg == HG_STOMACH) return deadlock_esp::SLOT_SPINE_1;
    if (hg == HG_PELVIS)  return deadlock_esp::SLOT_PELVIS;
    if (hg == HG_ARM_R)   return deadlock_esp::SLOT_ARM_UP_R;
    if (hg == HG_ARM_L)   return deadlock_esp::SLOT_ARM_UP_L;
    if (hg == HG_LEG_R)   return deadlock_esp::SLOT_LEG_UP_R;
    if (hg == HG_LEG_L)   return deadlock_esp::SLOT_LEG_UP_L;
    return deadlock_esp::SLOT_HEAD;
}

bool aim_master_active() {
    if (gui::config::combat::aim_master is null) return false;
    return gui::config::combat::aim_master.is_active();
}

bool silent_aim_active() {
    if (gui::config::combat::silent_aim_key is null) return false;
    return gui::config::combat::silent_aim_key.is_active();
}

array<int> build_slot_priority() {
    array<int> result;
    array<int> prio_hg = { HG_HEAD, HG_CHEST, HG_STOMACH };
    array<int> prio_main = { 0, 2, 3 };
    for (uint pi = 0; pi < prio_hg.length(); pi++) {
        if (gui::config::combat::aim_priority is null) break;
        if (!gui::config::combat::aim_priority.get(int(pi))) continue;
        if (gui::config::combat::aim_hitgroups is null) continue;
        if (!gui::config::combat::aim_hitgroups.get(prio_main[pi])) continue;
        result.insertLast(hg_to_slot(prio_hg[pi]));
    }
    for (int hi = 0; hi < HG_COUNT; hi++) {
        if (gui::config::combat::aim_hitgroups is null) break;
        if (!gui::config::combat::aim_hitgroups.get(hi)) continue;
        int slot = hg_to_slot(hi);
        if (result.find(slot) >= 0) continue;
        result.insertLast(slot);
    }
    if (result.length() == 0)
        result.insertLast(deadlock_esp::SLOT_HEAD);
    return result;
}

bool has_priority_hitgroup() {
    if (gui::config::combat::aim_priority is null) return false;
    if (gui::config::combat::aim_hitgroups is null) return false;
    array<int> prio_hg = { HG_HEAD, HG_CHEST, HG_STOMACH };
    array<int> prio_main = { 0, 2, 3 };
    for (uint pi = 0; pi < prio_hg.length(); pi++) {
        if (!gui::config::combat::aim_priority.get(int(pi))) continue;
        if (gui::config::combat::aim_hitgroups.get(prio_main[pi])) return true;
    }
    return false;
}
void draw_fov_circle(bool legit_active, bool rage_active) {
    if (gui::config::combat::aim_fov_draw is null || !gui::config::combat::aim_fov_draw.get()) return;
    if (gui::config::combat::aim_fov is null) return;
    vector2 vp = window::get_viewport();
    float cx = vp.x * 0.5f;
    float cy = vp.y * 0.5f;
    color_t col = gui::config::combat::aim_fov_color !is null
        ? gui::config::combat::aim_fov_color.get()
        : color_t(255, 255, 255, 180);
    if (legit_active) {
        float fov_deg = gui::config::combat::aim_fov.get();
        float fov_rad = fov_deg * (float(M_PI) / 180.0f);
        float r = float(vp.y) * 0.5f * tan(fov_rad);
        if (r < 1.0f) r = 1.0f;
        draw_circle(cx, cy, r, col.r, col.g, col.b, col.a, 1.0f, false);
    }
    if (rage_active) {
        float rage_deg = 100.0f;
        float rage_rad = rage_deg * (float(M_PI) / 180.0f) * 0.5f;
        float r = float(vp.y) * 0.5f * tan(rage_rad);
        if (r < 1.0f) r = 1.0f;
        uint8 a = uint8(col.a > 140 ? col.a - 60 : 80);
        draw_circle(cx, cy, r, col.r, col.g, col.b, a, 1.0f, false);
    }
}

void run() {
    bool legit_active = aim_master_active();
    bool rage_active = silent_aim_active();
    draw_fov_circle(legit_active, rage_active);
    if (!legit_active && !rage_active) {
        g_has_angles = false;
        silent_stop();
        debug_state(0, "state=IDLE aim master and silent key inactive");
        return;
    }
    if (!process::is_alive(globals::process.proc)) {
        silent_stop();
        debug_state(1, "state=NO_PROC process not alive");
        return;
    }
    uint64 base = globals::client_base;
    if (base == 0) {
        silent_stop();
        debug_state(2, "state=NO_CLIENT client.dll base zero");
        return;
    }
    if (globals::engine2_base == 0) {
        silent_stop();
        debug_state(3, "state=NO_ENGINE engine2.dll base zero");
        return;
    }

    uint64 entity_list = globals::process.proc.ru64(globals::engine2_base + deadlock::offsets::dwEntityList);
    if (entity_list == 0) {
        silent_stop();
        debug_state(4, "state=NO_ENTITY_LIST entity list pointer null");
        return;
    }

    uint64 lp_ctlr = 0;
    if (deadlock::offsets::dwLocalPlayerPawn != 0)
        lp_ctlr = globals::process.proc.ru64(base + deadlock::offsets::dwLocalPlayerPawn);
    if (lp_ctlr == 0)
        lp_ctlr = deadlock_esp::resolve_ent_by_index(entity_list, 1);

    uint8 local_team = 0;
    uint64 lp_pawn = 0;
    vector3 eye = vector3(0.0, 0.0, 0.0);
    bool have_eye = false;
    if (lp_ctlr != 0) {
        local_team = globals::process.proc.ru8(lp_ctlr + deadlock::offsets::ctlr_m_iTeamNum);
        uint32 lp_hPawn = globals::process.proc.ru32(lp_ctlr + deadlock::offsets::ctlr_m_hPawn);
        if (lp_hPawn != 0 && lp_hPawn != 0xFFFFFFFF) {
            lp_pawn = deadlock_esp::resolve_ent_by_index(entity_list, lp_hPawn & 0x7FFF);
            if (lp_pawn != 0) {
                uint64 lp_scene = globals::process.proc.ru64(lp_pawn + deadlock::offsets::m_pGameSceneNode);
                if (lp_scene != 0) {
                    vector3 lp_feet = process::read_vector3f(globals::process.proc, lp_scene + deadlock::offsets::gsn_m_vecAbsOrigin);
                    vector3 lp_view = process::read_vector3f(globals::process.proc, lp_pawn + deadlock::offsets::m_vecViewOffset);
                    eye = vector3(lp_feet.x + lp_view.x, lp_feet.y + lp_view.y, lp_feet.z + lp_view.z);
                    have_eye = true;
                }
            }
        }
    }

    matrix4x4 vm;
    if (deadlock::offsets::dwViewMatrix != 0)
        vm.readas_float(globals::process.proc, base + deadlock::offsets::dwViewMatrix);

    vector2 vp = window::get_viewport();
    float cx = vp.x * 0.5f;
    float cy = vp.y * 0.5f;

    float fov_deg      = gui::config::combat::aim_fov          !is null ? gui::config::combat::aim_fov.get()          : 5.0f;
    float smooth_v     = gui::config::combat::aim_smooth       !is null ? gui::config::combat::aim_smooth.get()       : 5.0f;
    float max_dist_m   = gui::config::combat::aim_max_dist     !is null ? gui::config::combat::aim_max_dist.get()     : 100.0f;
    bool  vis_gate     = gui::config::combat::aim_vis_gate     !is null && gui::config::combat::aim_vis_gate.get();
    float switch_delay_ms = gui::config::combat::aim_target_delay !is null ? gui::config::combat::aim_target_delay.get() : 225.0f;

    if (smooth_v < 1.0f) smooth_v = 1.0f;
    float fov_rad  = fov_deg * (float(M_PI) / 180.0f);
    float fov_px   = float(vp.y) * 0.5f * tan(fov_rad);
    if (rage_active && !legit_active) fov_px = 1.0e9f;
    float max_dist_u = max_dist_m * 52.5f;

    array<int> slot_prio = build_slot_priority();

    uint64 best_pawn = 0;
    vector2 best_screen = vector2(0.0, 0.0);
    vector3 best_pos = vector3(0.0, 0.0, 0.0);
    float best_dist_px = 1.0e9f;
    int best_slot = -1;

    int scanned = 0;
    int candidates = 0;
    int skipped_self = 0;
    int skipped_team = 0;
    int skipped_dead = 0;
    int skipped_scene = 0;
    int skipped_model = 0;
    int skipped_bone = 0;
    int skipped_vis = 0;
    int skipped_proj = 0;
    int skipped_fov = 0;

    for (uint32 ci = 1; ci <= 64; ci++) {
        uint64 ctlr = deadlock_esp::resolve_ent_by_index(entity_list, ci);
        if (ctlr == 0) continue;
        scanned++;
        if (ctlr == lp_ctlr) { skipped_self++; continue; }

        uint32 hPawn = globals::process.proc.ru32(ctlr + deadlock::offsets::ctlr_m_hPawn);
        if (hPawn == 0 || hPawn == 0xFFFFFFFF) continue;
        uint64 pawn = deadlock_esp::resolve_ent_by_index(entity_list, hPawn & 0x7FFF);
        if (pawn == 0) continue;
        candidates++;
        if (pawn == lp_pawn) { skipped_self++; continue; }

        uint32 hCtlr = globals::process.proc.ru32(pawn + deadlock::offsets::m_hController);
        if ((hCtlr & 0x7FFF) != ci) continue;

        uint8 team = globals::process.proc.ru8(pawn + deadlock::offsets::m_iTeamNum);
        if (team != 2 && team != 3) { skipped_team++; continue; }
        if ((local_team == 2 || local_team == 3) && team == local_team) { skipped_team++; continue; }

        int health = globals::process.proc.r32(pawn + deadlock::offsets::m_iHealth);
        uint8 life = globals::process.proc.ru8(pawn + deadlock::offsets::m_lifeState);
        if (health <= 0 || life != 0) { skipped_dead++; continue; }

        uint64 scene = globals::process.proc.ru64(pawn + deadlock::offsets::m_pGameSceneNode);
        if (scene == 0) { skipped_scene++; continue; }
        uint8 dormant = globals::process.proc.ru8(scene + deadlock::offsets::gsn_m_bDormant);
        if (dormant != 0) { skipped_scene++; continue; }

        if (have_eye && max_dist_u > 0.0f) {
            vector3 ef = process::read_vector3f(globals::process.proc, scene + deadlock::offsets::gsn_m_vecAbsOrigin);
            double ddx = ef.x - eye.x;
            double ddy = ef.y - eye.y;
            double ddz = ef.z - eye.z;
            if (float(sqrt(ddx * ddx + ddy * ddy + ddz * ddz)) > max_dist_u) continue;
        }

        uint64 model_state = scene + deadlock::offsets::sn_m_modelState;
        uint64 bone_arr = globals::process.proc.ru64(model_state + deadlock::offsets::ms_pBoneArray);
        uint64 hmodel = globals::process.proc.ru64(model_state + deadlock::offsets::ms_pModel);
        uint64 model_ptr = (hmodel != 0) ? globals::process.proc.ru64(hmodel) : uint64(0);
        if (model_ptr == 0 || bone_arr == 0) { skipped_model++; continue; }
        uint32 num_bones = globals::process.proc.ru32(model_ptr + deadlock::offsets::mdl_numBones);
        if (num_bones == 0 || num_bones > 1024) { skipped_model++; continue; }

        deadlock_esp::BoneMap@ bm = deadlock_esp::resolve_bone_map(model_ptr, num_bones);
        if (bm is null || !bm.valid) { skipped_model++; continue; }

        bool pawn_has_bone = false;
        for (uint si = 0; si < slot_prio.length(); si++) {
            int bidx = bm.idx[slot_prio[si]];
            if (bidx < 0 || uint32(bidx) >= num_bones) continue;
            pawn_has_bone = true;
            vector3 chosen_pos = process::read_vector3f(globals::process.proc, bone_arr + uint64(bidx) * deadlock::offsets::bone_stride);

            if (vis_gate && have_eye && deadlock_vis::is_loaded()) {
                if (deadlock_vis::query(eye, chosen_pos) != deadlock_vis::STATE_VISIBLE) { skipped_vis++; continue; }
            }

            vector2 bone_s;
            if (!source2_world_to_screen(chosen_pos, vm, bone_s, vp)) { skipped_proj++; continue; }

            float dx = bone_s.x - cx;
            float dy = bone_s.y - cy;
            float dist_px = sqrt(dx * dx + dy * dy);
            if (dist_px > fov_px) { skipped_fov++; continue; }

            if (pawn != g_last_target && switch_delay_ms > 0.0f) {
                uint64 now = get_tickcount64();
                if (g_last_target != 0 && now - g_target_switch_t < uint64(switch_delay_ms)) continue;
            }

            if (dist_px < best_dist_px) {
                best_dist_px = dist_px;
                best_pawn = pawn;
                best_screen = bone_s;
                best_pos = chosen_pos;
                best_slot = slot_prio[si];
            }
        }
        if (!pawn_has_bone) { skipped_bone++; continue; }
    }

    if (best_pawn == 0) {
        g_has_angles = false;
        g_last_target = 0;
        silent_stop();
        debug_heartbeat("state=NO_TARGET scanned=" + scanned + " candidates=" + candidates + " self=" + skipped_self + " team=" + skipped_team + " dead=" + skipped_dead + " scene=" + skipped_scene + " model=" + skipped_model + " bone=" + skipped_bone + " vis=" + skipped_vis + " proj=" + skipped_proj + " fov=" + skipped_fov + " lp=" + formatUInt(lp_ctlr, "0H", 16) + " lp_team=" + local_team);
        return;
    }

    if (best_pawn != g_last_target) {
        g_last_target = best_pawn;
        g_target_switch_t = get_tickcount64();
    }

    float move_x = best_screen.x - cx;
    float move_y = best_screen.y - cy;
    int step_x = 0;
    int step_y = 0;

    if (legit_active) {
        step_x = int(move_x / smooth_v);
        step_y = int(move_y / smooth_v);

        if (step_x == 0 && abs(move_x) >= 1.0f)
            step_x = move_x > 0.0f ? 1 : -1;
        if (step_y == 0 && abs(move_y) >= 1.0f)
            step_y = move_y > 0.0f ? 1 : -1;

        if (step_x != 0 || step_y != 0)
            mouse_move_relative(step_x, step_y);
    }

    bool lmb_now = key_down(0x01);
    bool cursor_m1_now = cursor::m1_down;
    bool primary_fire = lmb_now || cursor_m1_now;
    bool wrote_silent = false;
    if (rage_active && have_eye) {
        double dx = double(best_pos.x) - double(eye.x);
        double dy = double(best_pos.y) - double(eye.y);
        double dz = double(best_pos.z) - double(eye.z);
        double dist2d = sqrt(dx * dx + dy * dy);
        if (dist2d > 0.0001) {
            double yaw_deg   = atan2(dy, dx) * (180.0 / M_PI);
            double pitch_deg = -atan2(dz, dist2d) * (180.0 / M_PI);
            if (pitch_deg >  89.0) pitch_deg =  89.0;
            if (pitch_deg < -89.0) pitch_deg = -89.0;
            g_cur_pitch = float(pitch_deg);
            g_cur_yaw   = float(yaw_deg);
            g_has_angles = true;
            if (primary_fire) {
                publish_silent(true, g_cur_pitch, g_cur_yaw, lp_ctlr);
                wrote_silent = true;
            }
        }
    }
    if (!wrote_silent) silent_stop();

    string mode = "TARGET";
    if (wrote_silent)
        mode = "SILENT_FIRE";
    else if (rage_active)
        mode = "SILENT_TARGET";
    else if (legit_active)
        mode = "AIMING";
    debug_heartbeat("state=" + mode + " lmb_key=" + (lmb_now ? "1" : "0") + " cursor_m1=" + (cursor_m1_now ? "1" : "0") + " target=" + formatUInt(best_pawn, "0H", 16) + " dist_px=" + formatFloat(best_dist_px, "", 0, 1) + " move=(" + step_x + "," + step_y + ") slot=" + best_slot + " pos=(" + formatFloat(float(best_pos.x), "", 0, 1) + "," + formatFloat(float(best_pos.y), "", 0, 1) + "," + formatFloat(float(best_pos.z), "", 0, 1) + ") lp=" + formatUInt(lp_ctlr, "0H", 16) + " lp_team=" + local_team);
}

}




