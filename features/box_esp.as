namespace deadlock_esp {
    int    g_last_state = -1;
    uint64 g_last_heartbeat_ms = 0;
    uint64 g_health_text_font = 0;
    const uint g_heartbeat_interval_ms = 2000;

    const int SLOT_PELVIS       = 0;
    const int SLOT_SPINE_0      = 1;
    const int SLOT_SPINE_1      = 2;
    const int SLOT_SPINE_2      = 3;
    const int SLOT_SPINE_3      = 4;
    const int SLOT_NECK         = 5;
    const int SLOT_HEAD         = 6;
    const int SLOT_ARM_UP_R     = 7;
    const int SLOT_ARM_LO_R     = 8;
    const int SLOT_HAND_R       = 9;
    const int SLOT_ARM_UP_L     = 10;
    const int SLOT_ARM_LO_L     = 11;
    const int SLOT_HAND_L       = 12;
    const int SLOT_LEG_UP_R     = 13;
    const int SLOT_LEG_LO_R     = 14;
    const int SLOT_ANKLE_R      = 15;
    const int SLOT_LEG_UP_L     = 16;
    const int SLOT_LEG_LO_L     = 17;
    const int SLOT_ANKLE_L      = 18;
    const int SLOT_COUNT        = 19;

    array<string> BONE_NAMES = {
        "pelvis",
        "spine_0", "spine_1", "spine_2", "spine_3",
        "neck_0",
        "head",
        "arm_upper_R", "arm_lower_R", "hand_R",
        "arm_upper_L", "arm_lower_L", "hand_L",
        "leg_upper_R", "leg_lower_R", "ankle_R",
        "leg_upper_L", "leg_lower_L", "ankle_L"
    };

    array<int> SKEL_PAIRS = {
        0,1,   1,2,   2,3,   3,4,
        4,5,
        4,7,   7,8,   8,9,
        4,10,  10,11, 11,12,
        0,13,  13,14, 14,15,
        0,16,  16,17, 17,18
    };

    class BoneMap {
        array<int> idx;
        bool valid;
        BoneMap() {
            idx.resize(SLOT_COUNT);
            for (int i = 0; i < SLOT_COUNT; i++) idx[i] = -1;
            valid = false;
        }
    }

    dictionary g_bone_maps;
    hash_set g_bones_dumped;

    BoneMap@ resolve_bone_map(uint64 model_ptr, uint32 num_bones) {
        string key = formatUInt(model_ptr, "H", 16);
        if (g_bone_maps.exists(key)) {
            BoneMap@ cached;
            g_bone_maps.get(key, @cached);
            return cached;
        }
        BoneMap@ bm = BoneMap();
        uint64 names_ptr = globals::process.proc.ru64(model_ptr + deadlock::offsets::mdl_boneNames);
        if (names_ptr == 0 || num_bones == 0 || num_bones > 1024) {
            g_bone_maps.set(key, @bm);
            return bm;
        }

        dictionary name_to_idx;
        for (uint32 i = 0; i < num_bones; i++) {
            uint64 np = globals::process.proc.ru64(names_ptr + uint64(i) * 8);
            if (np == 0) continue;
            string nm = globals::process.proc.rs(np, 48);
            if (nm.length() == 0) continue;
            if (!name_to_idx.exists(nm)) name_to_idx.set(nm, int64(i));
        }

        for (int s = 0; s < SLOT_COUNT; s++) {
            int64 raw = -1;
            if (name_to_idx.get(BONE_NAMES[s], raw)) {
                bm.idx[s] = int(raw);
            }
        }

        bm.valid = (bm.idx[SLOT_PELVIS] >= 0 && bm.idx[SLOT_HEAD] >= 0);
        g_bone_maps.set(key, @bm);

        if (debug_enabled()) {
            string missing = "";
            for (int s = 0; s < SLOT_COUNT; s++) {
                if (bm.idx[s] < 0) missing += (missing.length() > 0 ? "," : "") + BONE_NAMES[s];
            }
            log_console("[esp] bone_map model=0x" + formatUInt(model_ptr, "H", 16)
                + " bones=" + num_bones
                + " valid=" + (bm.valid ? "1" : "0")
                + (missing.length() > 0 ? (" missing=" + missing) : ""));
        }

        return bm;
    }

    void dump_bone_names_once(uint64 pawn, uint64 model_ptr, uint64 bone_arr, const vector3 &in feet, uint32 num_bones) {
        if (model_ptr == 0 || bone_arr == 0 || num_bones == 0 || num_bones > 512) return;
        if (g_bones_dumped.contains(pawn)) return;
        g_bones_dumped.insert(pawn);
        uint64 names_ptr = globals::process.proc.ru64(model_ptr + deadlock::offsets::mdl_boneNames);
        if (names_ptr == 0) return;
        log_console("[esp] bone dump pawn=0x" + formatUInt(pawn, "H", 16) + " model=0x" + formatUInt(model_ptr, "H", 16) + " num_bones=" + num_bones);
        for (uint i = 0; i < num_bones; i++) {
            uint64 np = globals::process.proc.ru64(names_ptr + uint64(i) * 8);
            string nm = (np != 0) ? globals::process.proc.rs(np, 48) : "";
            vector3 bp = process::read_vector3f(globals::process.proc, bone_arr + uint64(i) * deadlock::offsets::bone_stride);
            double dx = bp.x - feet.x;
            double dy = bp.y - feet.y;
            double dz = bp.z - feet.z;
            int dist = int(sqrt(dx*dx + dy*dy + dz*dz));
            log_console("[esp]   [" + i + "] '" + nm + "' dist=" + dist);
        }
    }

    bool debug_enabled() {
        return gui::config::misc::debug_logger !is null && gui::config::misc::debug_logger.get();
    }

    void emit(const string &in msg) {
        log_console("[esp] " + msg);
    }

    void emit_on_change(int state, const string &in msg) {
        if (!debug_enabled()) return;
        if (state == g_last_state) return;
        g_last_state = state;
        emit(msg);
    }

    bool heartbeat_due() {
        if (!debug_enabled()) return false;
        uint64 now = get_tickcount64();
        if (now - g_last_heartbeat_ms < g_heartbeat_interval_ms) return false;
        g_last_heartbeat_ms = now;
        return true;
    }

    uint64 health_text_font() {
        if (g_health_text_font == 0)
            g_health_text_font = create_font_mem("BricolageHP", 9, bricolage_byte_array, true, false);
        return g_health_text_font;
    }

    color_t dynamic_health_color(float ratio) {
        if (ratio < 0.0f) ratio = 0.0f;
        if (ratio > 1.0f) ratio = 1.0f;

        float r = 255.0f;
        float g = 60.0f;
        float b = 60.0f;

        if (ratio <= 0.5f) {
            float t = ratio / 0.5f;
            r = 255.0f;
            g = 60.0f + (165.0f - 60.0f) * t;
            b = 60.0f + (0.0f - 60.0f) * t;
        } else {
            float t = (ratio - 0.5f) / 0.5f;
            r = 255.0f + (80.0f - 255.0f) * t;
            g = 165.0f + (220.0f - 165.0f) * t;
            b = 0.0f + (90.0f - 0.0f) * t;
        }

        return color_t(uint8(r), uint8(g), uint8(b), 255);
    }
    uint64 resolve_ent_by_index(uint64 ent_list, uint32 idx) {
        if (idx == 0 || idx >= 0x7FFF) return 0;
        uint64 chunk = globals::process.proc.ru64(ent_list + 0x10 + uint64(idx >> 9) * 8);
        if (chunk == 0) return 0;
        uint64 identity = chunk + uint64(idx & 0x1FF) * deadlock::offsets::entity_chunk_stride;
        return globals::process.proc.ru64(identity + deadlock::offsets::entity_ptr_in_chunk);
    }

    void run() {
        bool box_active      = gui::visuals::box_esp_active();
        bool name_active     = gui::visuals::name_esp_active();
        bool health_active   = gui::visuals::health_esp_active();
        bool skeleton_active = gui::visuals::skeleton_esp_active();
        bool distance_active = gui::visuals::distance_esp_active();
        if (!box_active && !name_active && !health_active && !skeleton_active && !distance_active) return;

        if (!process::is_alive(globals::process.proc)) {
            emit_on_change(1, "state=NO_PROC process not alive");
            return;
        }

        uint64 base = globals::client_base;
        if (base == 0) {
            emit_on_change(2, "state=NO_CLIENT client.dll base zero");
            return;
        }

        uint64 lp_ctlr = 0;
        if (deadlock::offsets::dwLocalPlayerPawn != 0)
            lp_ctlr = globals::process.proc.ru64(base + deadlock::offsets::dwLocalPlayerPawn);

        uint8 local_team = 0;
        if (lp_ctlr != 0)
            local_team = globals::process.proc.ru8(lp_ctlr + deadlock::offsets::ctlr_m_iTeamNum);

        uint64 entity_list = globals::process.proc.ru64(globals::engine2_base + deadlock::offsets::dwEntityList);

        uint64 lp_pawn = 0;
        if (lp_ctlr != 0 && entity_list != 0) {
            uint32 lp_hPawn = globals::process.proc.ru32(lp_ctlr + deadlock::offsets::ctlr_m_hPawn);
            if (lp_hPawn != 0 && lp_hPawn != 0xFFFFFFFF)
                lp_pawn = resolve_ent_by_index(entity_list, lp_hPawn & 0x7FFF);
        }

        vector3 lp_feet = vector3(0.0, 0.0, 0.0);
        vector3 lp_eye  = vector3(0.0, 0.0, 0.0);
        bool have_lp_eye = false;
        if (lp_pawn != 0) {
            uint64 lp_scene = globals::process.proc.ru64(lp_pawn + deadlock::offsets::m_pGameSceneNode);
            if (lp_scene != 0) {
                lp_feet = process::read_vector3f(globals::process.proc, lp_scene + deadlock::offsets::gsn_m_vecAbsOrigin);
                vector3 lp_view = process::read_vector3f(globals::process.proc, lp_pawn + deadlock::offsets::m_vecViewOffset);
                lp_eye = vector3(lp_feet.x + lp_view.x, lp_feet.y + lp_view.y, lp_feet.z + lp_view.z);
                have_lp_eye = true;
            }
        }

        matrix4x4 vm;
        if (deadlock::offsets::dwViewMatrix != 0)
            vm.readas_float(globals::process.proc, base + deadlock::offsets::dwViewMatrix);

        if (entity_list == 0) {
            emit_on_change(5, "state=NO_ENTITY_LIST entity list pointer null");
            return;
        }

        vector2 vp = window::get_viewport();
        bool vis_check = gui::visuals::vis_check_active();

        int scanned  = 0;
        int candidates = 0;
        int passed   = 0;
        int drawn    = 0;
        int skipped_self = 0;
        int skipped_backref = 0;
        int skipped_team = 0;
        int skipped_dead = 0;
        int skipped_scene = 0;
        int skipped_proj = 0;

        deadlock_vis::frame_begin();

        for (uint32 ci = 1; ci <= 64; ci++) {
            uint64 ctlr = resolve_ent_by_index(entity_list, ci);
            if (ctlr == 0) continue;
            scanned++;

            if (ctlr == lp_ctlr) { skipped_self++; continue; }

            uint32 hPawn = globals::process.proc.ru32(ctlr + deadlock::offsets::ctlr_m_hPawn);
            if (hPawn == 0 || hPawn == 0xFFFFFFFF) continue;
            uint32 pawn_idx = hPawn & 0x7FFF;

            uint64 pawn = resolve_ent_by_index(entity_list, pawn_idx);
            if (pawn == 0) continue;
            candidates++;

            uint32 hCtlr = globals::process.proc.ru32(pawn + deadlock::offsets::m_hController);
            uint32 ctlr_back_idx = hCtlr & 0x7FFF;
            if (ctlr_back_idx != ci) { skipped_backref++; continue; }

            uint8 team = globals::process.proc.ru8(pawn + deadlock::offsets::m_iTeamNum);
            if (team != 2 && team != 3) { skipped_team++; continue; }
            if (local_team == 2 || local_team == 3) {
                if (team == local_team) { skipped_team++; continue; }
            }

            int   health = globals::process.proc.r32(pawn + deadlock::offsets::m_iHealth);
            uint8 life   = globals::process.proc.ru8(pawn + deadlock::offsets::m_lifeState);
            if (health <= 0 || life != 0) { skipped_dead++; continue; }

            uint64 scene = globals::process.proc.ru64(pawn + deadlock::offsets::m_pGameSceneNode);
            if (scene == 0) { skipped_scene++; continue; }
            uint8 dormant = globals::process.proc.ru8(scene + deadlock::offsets::gsn_m_bDormant);
            if (dormant != 0) { skipped_scene++; continue; }

            vector3 feet     = process::read_vector3f(globals::process.proc, scene + deadlock::offsets::gsn_m_vecAbsOrigin);
            vector3 view_off = process::read_vector3f(globals::process.proc, pawn + deadlock::offsets::m_vecViewOffset);
            vector3 head     = vector3(feet.x, feet.y, feet.z + view_off.z + 12.0);

            vector2 feet_s, head_s;
            if (!source2_world_to_screen(feet, vm, feet_s, vp)) { skipped_proj++; continue; }
            if (!source2_world_to_screen(head, vm, head_s, vp)) { skipped_proj++; continue; }

            double h = feet_s.y - head_s.y;
            if (h < 5.0) { skipped_proj++; continue; }
            double w  = h * 0.5;
            double bx = head_s.x - w * 0.5;
            double by = head_s.y;

            int vis = deadlock_vis::STATE_VISIBLE;
            if (have_lp_eye && deadlock_vis::is_loaded()) {
                vis = deadlock_vis::query(lp_eye, head);
            }
            bool visible = (vis == deadlock_vis::STATE_VISIBLE);
            if (vis_check && !visible) { passed++; continue; }

            color_t outline_c = color_t(0, 0, 0, 220);
            color_t main_c = visible
                ? (gui::config::visuals::box_esp_color_visible  !is null ? gui::config::visuals::box_esp_color_visible.get()  : color_t(160, 255, 110, 255))
                : (gui::config::visuals::box_esp_color_occluded !is null ? gui::config::visuals::box_esp_color_occluded.get() : color_t(255, 110, 110, 255));

            if (box_active) {
                int box_style = 0;
                if (gui::config::visuals::box_esp_style !is null)
                    box_style = gui::config::visuals::box_esp_style.get();

                if (box_style == 0) {
                    //renderer::rect::draw(vector2(bx - 1, by - 1), vector2(w + 2, h + 2), outline_c, 1.0f);
                    //renderer::rect::draw(vector2(bx + 1, by + 1), vector2(w - 2, h - 2), outline_c, 1.0f);
                    renderer::line::draw(vector2(bx, by),       vector2(bx + w, by),     main_c, 1.0f);
                    renderer::line::draw(vector2(bx + w, by),   vector2(bx + w, by + h), main_c, 1.0f);
                    renderer::line::draw(vector2(bx + w, by + h), vector2(bx, by + h),   main_c, 1.0f);
                    renderer::line::draw(vector2(bx, by + h),   vector2(bx, by),         main_c, 1.0f);
                } else if (box_style == 1) {
                    double arm_w = w * 0.28;
                    double arm_h = h * 0.18;
                    if (arm_w < 3.0) arm_w = 3.0;
                    if (arm_h < 3.0) arm_h = 3.0;
                    double x0 = bx, y0 = by, x1 = bx + w, y1 = by + h;
                    renderer::line::draw(vector2(x0, y0), vector2(x0 + arm_w, y0), main_c, 1.0f);
                    renderer::line::draw(vector2(x0, y0), vector2(x0, y0 + arm_h), main_c, 1.0f);
                    renderer::line::draw(vector2(x1, y0), vector2(x1 - arm_w, y0), main_c, 1.0f);
                    renderer::line::draw(vector2(x1, y0), vector2(x1, y0 + arm_h), main_c, 1.0f);
                    renderer::line::draw(vector2(x0, y1), vector2(x0 + arm_w, y1), main_c, 1.0f);
                    renderer::line::draw(vector2(x0, y1), vector2(x0, y1 - arm_h), main_c, 1.0f);
                    renderer::line::draw(vector2(x1, y1), vector2(x1 - arm_w, y1), main_c, 1.0f);
                    renderer::line::draw(vector2(x1, y1), vector2(x1, y1 - arm_h), main_c, 1.0f);
                } else if (box_style == 2) {
                    const int seg = 32;
                    double rad_world = 38.0;
                    array<vector2> pts(seg + 1);
                    array<bool>    pok(seg + 1);
                    for (int i = 0; i <= seg; i++) {
                        float ang = float(double(i) * M_TAU / double(seg));
                        vector3 wp = vector3(feet.x + cos(ang) * rad_world, feet.y + sin(ang) * rad_world, feet.z);
                        vector2 sp;
                        pok[i] = source2_world_to_screen(wp, vm, sp, vp);
                        pts[i] = sp;
                    }
                    for (int i = 0; i < seg; i++) {
                        if (!pok[i] || !pok[i+1]) continue;
                        renderer::line::draw(pts[i], pts[i+1], main_c, 1.0f);
                    }
                }
            }

            if (name_active) {
                string nm = globals::process.proc.rs(ctlr + deadlock::offsets::ctlr_m_iszPlayerName, 64);
                if (nm.length() > 0) {
                    vector2 ts = renderer::text::get_size(nm, EFont::BRICOLAGE);
                    color_t nc = gui::config::visuals::name_esp_color !is null
                        ? gui::config::visuals::name_esp_color.get()
                        : color_t(255, 255, 255, 255);
                    renderer::text::draw_shadowed(nm,
                        vector2(bx + w * 0.5 - ts.x * 0.5, by - ts.y - 2),
                        nc, color_t(0, 0, 0, 220), EFont::BRICOLAGE);
                }
            }

            if (health_active) {
                int max_hp = globals::process.proc.r32(pawn + deadlock::offsets::m_iMaxHealth);
                if (max_hp > 0) {
                    float ratio = float(health) / float(max_hp);
                    if (ratio < 0.0f) ratio = 0.0f;
                    if (ratio > 1.0f) ratio = 1.0f;
                    double bar_w = 3.0;
                    double bar_gap = 2.0;
                    double bar_x = bx - bar_w - bar_gap;
                    double bar_y = by;
                    double bar_h = h;
                    double fill_h = bar_h * double(ratio);
                    color_t bar_bg = color_t(0, 0, 0, 220);
                    color_t bar_c = color_t(80, 220, 90, 255);
                    if (gui::config::visuals::dynamic_health_esp !is null && gui::config::visuals::dynamic_health_esp.get()) {
                        bar_c = dynamic_health_color(ratio);
                    } else if (gui::config::visuals::health_esp_color !is null) {
                        bar_c = gui::config::visuals::health_esp_color.get();
                    }
                    renderer::rect::draw_filled(vector2(bar_x - 1, bar_y - 1), vector2(bar_w + 2, bar_h + 2), bar_bg);
                    renderer::rect::draw_filled(vector2(bar_x, bar_y + (bar_h - fill_h)), vector2(bar_w, fill_h), bar_c);
                    if (health < max_hp) {
                        string hp_txt = "" + health;
                        uint64 hp_font = health_text_font();
                        float hp_tw, hp_th;
                        get_text_size(hp_font, hp_txt, 0, 0, hp_tw, hp_th);
                        double hp_x = bar_x + bar_w * 0.5 - double(hp_tw) * 0.5;
                        double hp_y = bar_y + (bar_h - fill_h) - double(hp_th) - 2.0;
                        draw_text(hp_txt, float(hp_x), float(hp_y), 255, 255, 255, 255, hp_font, TE_SHADOW, 0, 0, 0, 220, 1.0f);
                    }
                }
            }

            if (distance_active && have_lp_eye) {
                double ddx = feet.x - lp_feet.x;
                double ddy = feet.y - lp_feet.y;
                double ddz = feet.z - lp_feet.z;
                double units = sqrt(ddx*ddx + ddy*ddy + ddz*ddz);
                double meters = units / 52.5;
                string dtxt = formatFloat(meters, "0", 0, 0) + "m";
                vector2 dts = renderer::text::get_size(dtxt, EFont::BRICOLAGE);
                color_t dcol = gui::config::visuals::distance_esp_color !is null
                    ? gui::config::visuals::distance_esp_color.get()
                    : color_t(220, 220, 220, 255);
                renderer::text::draw_shadowed(dtxt,
                    vector2(bx + w * 0.5 - dts.x * 0.5, by + h + 2),
                    dcol, color_t(0, 0, 0, 220), EFont::BRICOLAGE);
            }

            if (skeleton_active) {
                uint64 model_state = scene + deadlock::offsets::sn_m_modelState;
                uint64 bone_arr  = globals::process.proc.ru64(model_state + deadlock::offsets::ms_pBoneArray);
                uint64 hmodel    = globals::process.proc.ru64(model_state + deadlock::offsets::ms_pModel);
                uint64 model_ptr = (hmodel != 0) ? globals::process.proc.ru64(hmodel) : uint64(0);
                uint32 num_bones = (model_ptr != 0) ? globals::process.proc.ru32(model_ptr + deadlock::offsets::mdl_numBones) : uint32(0);

                if (bone_arr != 0 && model_ptr != 0 && num_bones > 0 && num_bones < 1024) {
                    if (debug_enabled())
                        dump_bone_names_once(pawn, model_ptr, bone_arr, feet, num_bones);

                    BoneMap@ bm = resolve_bone_map(model_ptr, num_bones);
                    if (bm !is null && bm.valid) {
                        color_t skel_c = visible
                            ? (gui::config::visuals::skeleton_esp_color_visible  !is null ? gui::config::visuals::skeleton_esp_color_visible.get()  : color_t(160, 255, 110, 255))
                            : (gui::config::visuals::skeleton_esp_color_occluded !is null ? gui::config::visuals::skeleton_esp_color_occluded.get() : color_t(255, 110, 110, 255));
                        color_t skel_bg = color_t(0, 0, 0, 220);
                        double max_bone_dist_sq = 512.0 * 512.0;

                        array<vector2> spos(SLOT_COUNT);
                        array<bool>    sok(SLOT_COUNT);
                        for (int s = 0; s < SLOT_COUNT; s++) {
                            sok[s] = false;
                            int bidx = bm.idx[s];
                            if (bidx < 0 || uint32(bidx) >= num_bones) continue;
                            uint64 bp = bone_arr + uint64(bidx) * deadlock::offsets::bone_stride;
                            vector3 bpos = process::read_vector3f(globals::process.proc, bp);
                            double dx = bpos.x - feet.x;
                            double dy = bpos.y - feet.y;
                            double dz = bpos.z - feet.z;
                            double d2 = dx*dx + dy*dy + dz*dz;
                            if (d2 > max_bone_dist_sq) continue;
                            vector2 bs;
                            if (!source2_world_to_screen(bpos, vm, bs, vp)) continue;
                            spos[s] = bs;
                            sok[s] = true;
                        }

                        uint pair_count = SKEL_PAIRS.length() / 2;
                        for (uint pi = 0; pi < pair_count; pi++) {
                            int a = SKEL_PAIRS[pi * 2];
                            int b = SKEL_PAIRS[pi * 2 + 1];
                            if (!sok[uint(a)] || !sok[uint(b)]) continue;
                            renderer::line::draw(spos[uint(a)], spos[uint(b)], skel_c, 1.0f);
                        }

                        if (sok[uint(SLOT_HEAD)]) {
                            vector2 hp = spos[uint(SLOT_HEAD)];
                            float head_r = float(h) * 0.075f;
                            if (head_r < 2.5f) head_r = 2.5f;
                            if (head_r > 11.0f) head_r = 11.0f;
                            //draw_circle(float(hp.x), float(hp.y), head_r + 1.0f, skel_bg.r, skel_bg.g, skel_bg.b, skel_bg.a, 1.5f, false);
                            draw_circle(float(hp.x), float(hp.y), head_r,        skel_c.r,  skel_c.g,  skel_c.b,  skel_c.a,  1.0f, false);
                        }
                    }
                }
            }

            passed++;
            drawn++;
        }

        deadlock_vis::frame_end();

        emit_on_change(6, string::format("state=IN_GAME lp_ctlr=%x local_team=%d").x(lp_ctlr).d(int(local_team)).str());

        if (heartbeat_due()) {
            uint vq = 0; uint vh = 0;
            deadlock_vis::get_stats(vq, vh);
            int vs = deadlock_vis::load_state();
            emit(string::format("hb ctlrs_scanned=%d candidates=%d passed=%d drawn=%d | skipped self=%d backref=%d team=%d dead=%d scene=%d proj=%d | vis_check=%d")
                .d(scanned).d(candidates).d(passed).d(drawn)
                .d(skipped_self).d(skipped_backref).d(skipped_team).d(skipped_dead).d(skipped_scene).d(skipped_proj)
                .d(vis_check ? 1 : 0).str());
            emit("hb vis state=" + vs + " (0=idle 1=loading 2=ready 3=failed) tris=" + deadlock_vis::tri_count() + " nodes=" + deadlock_vis::node_count() + " queries_last_frame=" + vq + " hits_last_frame=" + vh + " lp_eye_have=" + (have_lp_eye ? 1 : 0));
        }
    }
}


