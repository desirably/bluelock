namespace deadlock_wireframe {

    uint64 g_shader  = 0;
    uint64 g_vb      = 0;
    uint64 g_blend   = 0;
    uint64 g_cb      = 0;
    bool   g_ready   = false;

    array<uint8> cache_a;
    array<uint8> cache_b;
    uint cache_a_count = 0;
    uint cache_b_count = 0;
    int  front_idx = 0;

    atomic_int32 g_build_state;

    int  cur_cx = 0x7FFFFFFF;
    int  cur_cy = 0x7FFFFFFF;
    int  cur_cz = 0x7FFFFFFF;
    int  cur_density = -1;
    bool cur_valid   = false;

    int  req_cx = 0;
    int  req_cy = 0;
    int  req_cz = 0;
    int  req_density = 1;

    const int   CELL_SIZE      = 512;
    const float CACHE_RADIUS_2 = 3800.0f * 3800.0f;
    const uint  MAX_VERTS      = 131070;
    const uint  MAX_BYTES      = 131070 * 12;
    const uint  VB_CAP         = 131072;

    const float MIN_EDGE_LEN2  = 110.0f * 110.0f;
    const float MAX_EDGE_LEN2  = 8000.0f * 8000.0f;

    void init() {
        if (g_ready) return;

        string vs =
            "cbuffer CB : register(b0) {\n"
            "    row_major float4x4 view_matrix;\n"
            "    float4 color;\n"
            "}\n"
            "struct VS_IN { float3 pos : POSITION; };\n"
            "struct VS_OUT { float4 pos : SV_POSITION; };\n"
            "VS_OUT main(VS_IN v) {\n"
            "    VS_OUT o;\n"
            "    o.pos = mul(view_matrix, float4(v.pos, 1.0));\n"
            "    return o;\n"
            "}\n";

        string ps =
            "cbuffer CB : register(b0) {\n"
            "    row_major float4x4 view_matrix;\n"
            "    float4 color;\n"
            "}\n"
            "float4 main() : SV_TARGET { return color; }\n";

        g_shader = create_shader(vs, ps, "POSITION:0:FLOAT3");
        g_vb     = create_vertex_buffer(12, VB_CAP, true);
        g_blend  = create_blend_state(BLEND_SRC_ALPHA, BLEND_INV_SRC_ALPHA, BLEND_OP_ADD,
                                      BLEND_ONE, BLEND_INV_SRC_ALPHA, BLEND_OP_ADD);
        g_cb     = create_constant_buffer(96);
        g_ready  = (g_shader != 0 && g_vb != 0 && g_blend != 0 && g_cb != 0);

        cache_a.resize(MAX_BYTES);
        cache_b.resize(MAX_BYTES);
    }

    void write_float(array<uint8> &inout buf, uint off, float v) {
        uint bits = float_to_bits(v);
        buf[off+0] = uint8(bits & 0xFF);
        buf[off+1] = uint8((bits >> 8) & 0xFF);
        buf[off+2] = uint8((bits >> 16) & 0xFF);
        buf[off+3] = uint8((bits >> 24) & 0xFF);
    }

    void push_float_cb(array<uint8> &inout buf, float v) {
        uint bits = float_to_bits(v);
        buf.insertLast(uint8(bits & 0xFF));
        buf.insertLast(uint8((bits >> 8) & 0xFF));
        buf.insertLast(uint8((bits >> 16) & 0xFF));
        buf.insertLast(uint8((bits >> 24) & 0xFF));
    }

    void write_edge(array<uint8> &inout buf, uint wr,
                    float x0, float y0, float z0,
                    float x1, float y1, float z1) {
        write_float(buf, wr,      x0);
        write_float(buf, wr + 4,  y0);
        write_float(buf, wr + 8,  z0);
        write_float(buf, wr + 12, x1);
        write_float(buf, wr + 16, y1);
        write_float(buf, wr + 20, z1);
    }

    void fill_cache(array<uint8> &inout buf, uint step,
                    float ccx, float ccy, float ccz,
                    uint &out out_verts) {
        uint wr = 0;
        uint verts = 0;
        uint total = deadlock_vis::g_tri_count;
        uint surv = 0;

        for (uint i = 0; i < total; i++) {
            if (verts + 6 > MAX_VERTS) break;
            if (wr + 72 > MAX_BYTES) break;

            uint b = i * 9;
            float ax = deadlock_vis::g_tri[b+0];
            float ay = deadlock_vis::g_tri[b+1];
            float az = deadlock_vis::g_tri[b+2];

            float dx = ax - ccx;
            float dy = ay - ccy;
            float dz = az - ccz;
            if (dx*dx + dy*dy + dz*dz > CACHE_RADIUS_2) continue;

            uint s = surv;
            surv++;
            if (step > 1 && (s % step) != 0) continue;

            float bx = deadlock_vis::g_tri[b+3];
            float by = deadlock_vis::g_tri[b+4];
            float bz = deadlock_vis::g_tri[b+5];
            float cx_ = deadlock_vis::g_tri[b+6];
            float cy_ = deadlock_vis::g_tri[b+7];
            float cz_ = deadlock_vis::g_tri[b+8];

            float e1x = bx - ax; float e1y = by - ay; float e1z = bz - az;
            float e2x = cx_ - bx; float e2y = cy_ - by; float e2z = cz_ - bz;
            float e3x = ax - cx_; float e3y = ay - cy_; float e3z = az - cz_;
            float l1 = e1x*e1x + e1y*e1y + e1z*e1z;
            float l2 = e2x*e2x + e2y*e2y + e2z*e2z;
            float l3 = e3x*e3x + e3y*e3y + e3z*e3z;

            float lmax = l1 > l2 ? l1 : l2;
            if (l3 > lmax) lmax = l3;
            if (lmax < MIN_EDGE_LEN2) continue;
            if (lmax > MAX_EDGE_LEN2) continue;

            if (l1 >= MIN_EDGE_LEN2 && l1 <= MAX_EDGE_LEN2) {
                write_edge(buf, wr, ax, ay, az, bx, by, bz);
                wr += 24; verts += 2;
            }
            if (l2 >= MIN_EDGE_LEN2 && l2 <= MAX_EDGE_LEN2) {
                write_edge(buf, wr, bx, by, bz, cx_, cy_, cz_);
                wr += 24; verts += 2;
            }
            if (l3 >= MIN_EDGE_LEN2 && l3 <= MAX_EDGE_LEN2) {
                write_edge(buf, wr, cx_, cy_, cz_, ax, ay, az);
                wr += 24; verts += 2;
            }
        }

        out_verts = verts;
    }

    void build_worker(int cb_id, int di) {
        unregister_callback(cb_id);
        set_thread_to_lowest_priority();

        int cx = req_cx;
        int cy = req_cy;
        int cz = req_cz;
        int density = req_density;

        float ccx = float(cx) * float(CELL_SIZE) + float(CELL_SIZE) * 0.5f;
        float ccy = float(cy) * float(CELL_SIZE) + float(CELL_SIZE) * 0.5f;
        float ccz = float(cz) * float(CELL_SIZE) + float(CELL_SIZE) * 0.5f;

        int stride = 100 / density;
        if (stride < 1) stride = 1;
        uint step = uint(stride);

        int back = 1 - front_idx;
        uint verts = 0;

        if (back == 0) {
            if (cache_a.length() != MAX_BYTES) cache_a.resize(MAX_BYTES);
            fill_cache(cache_a, step, ccx, ccy, ccz, verts);
            cache_a_count = verts;
        } else {
            if (cache_b.length() != MAX_BYTES) cache_b.resize(MAX_BYTES);
            fill_cache(cache_b, step, ccx, ccy, ccz, verts);
            cache_b_count = verts;
        }

        g_build_state.store(2);
    }

    void kick_rebuild(int cx, int cy, int cz, int density) {
        req_cx = cx;
        req_cy = cy;
        req_cz = cz;
        req_density = density;
        g_build_state.store(1);
        register_callback(build_worker, 0, 0);
    }

    void render() {
        if (!gui::visuals::wireframe_active()) return;
        if (deadlock_vis::g_tri_count == 0) return;
        if (!process::is_alive(globals::process.proc)) return;

        uint64 base = globals::client_base;
        if (base == 0) return;

        init();
        if (!g_ready) return;

        uint64 lp_ctlr = 0;
        if (deadlock::offsets::dwLocalPlayerPawn != 0)
            lp_ctlr = globals::process.proc.ru64(base + deadlock::offsets::dwLocalPlayerPawn);
        if (lp_ctlr == 0) return;

        uint64 entity_list = globals::process.proc.ru64(globals::engine2_base + deadlock::offsets::dwEntityList);
        if (entity_list == 0) return;

        uint32 lp_hPawn = globals::process.proc.ru32(lp_ctlr + deadlock::offsets::ctlr_m_hPawn);
        if (lp_hPawn == 0 || lp_hPawn == 0xFFFFFFFF) return;
        uint32 pawn_idx = lp_hPawn & 0x7FFF;

        uint64 chunk = globals::process.proc.ru64(entity_list + 0x10 + uint64(pawn_idx >> 9) * 8);
        if (chunk == 0) return;
        uint64 identity = chunk + uint64(pawn_idx & 0x1FF) * deadlock::offsets::entity_chunk_stride;
        uint64 lp_pawn = globals::process.proc.ru64(identity + deadlock::offsets::entity_ptr_in_chunk);
        if (lp_pawn == 0) return;

        uint64 lp_scene = globals::process.proc.ru64(lp_pawn + deadlock::offsets::m_pGameSceneNode);
        if (lp_scene == 0) return;

        vector3 lp_origin = process::read_vector3f(globals::process.proc, lp_scene + deadlock::offsets::gsn_m_vecAbsOrigin);

        if (deadlock::offsets::dwViewMatrix == 0) return;

        int density = 3;
        if (gui::config::visuals::wireframe_density !is null)
            density = gui::config::visuals::wireframe_density.get();
        if (density < 1) density = 1;

        bool rainbow = false;
        if (gui::config::visuals::wireframe_rainbow !is null)
            rainbow = gui::config::visuals::wireframe_rainbow.get();

        float cr = 1.0f, cg = 1.0f, cbf = 1.0f, ca = 1.0f;
        if (rainbow) {
            double t  = double(get_tickcount64() % 6000) / 1000.0;
            double hh = t;
            double f  = hh - 2.0 * int(hh / 2.0);
            double x  = 1.0 - abs(f - 1.0);
            int hi    = int(hh);
            double rr = 0.0, gg = 0.0, bb = 0.0;
            if      (hi == 0) { rr = 1.0; gg = x;   }
            else if (hi == 1) { rr = x;   gg = 1.0; }
            else if (hi == 2) { gg = 1.0; bb = x;   }
            else if (hi == 3) { gg = x;   bb = 1.0; }
            else if (hi == 4) { rr = x;   bb = 1.0; }
            else              { rr = 1.0; bb = x;   }
            cr = float(rr); cg = float(gg); cbf = float(bb);
            if (gui::config::visuals::wireframe_color !is null) {
                color_t pc = gui::config::visuals::wireframe_color.get();
                ca = float(pc.a) / 255.0f;
            }
        } else if (gui::config::visuals::wireframe_color !is null) {
            color_t pc = gui::config::visuals::wireframe_color.get();
            cr  = float(pc.r) / 255.0f;
            cg  = float(pc.g) / 255.0f;
            cbf = float(pc.b) / 255.0f;
            ca  = float(pc.a) / 255.0f;
        }

        float ox = float(lp_origin.x);
        float oy = float(lp_origin.y);
        float oz = float(lp_origin.z);

        int cx = int(floor(ox / float(CELL_SIZE)));
        int cy = int(floor(oy / float(CELL_SIZE)));
        int cz = int(floor(oz / float(CELL_SIZE)));

        int st = g_build_state.load();
        if (st == 2) {
            front_idx = 1 - front_idx;
            cur_cx = req_cx;
            cur_cy = req_cy;
            cur_cz = req_cz;
            cur_density = req_density;
            cur_valid = true;
            g_build_state.store(0);
            st = 0;
        }

        if (st == 0) {
            if (!cur_valid || cx != cur_cx || cy != cur_cy || cz != cur_cz || density != cur_density) {
                kick_rebuild(cx, cy, cz, density);
            }
        }

        uint front_count = (front_idx == 0) ? cache_a_count : cache_b_count;
        if (front_count == 0) return;

        array<uint8> mat_bytes;
        globals::process.proc.rvm(base + deadlock::offsets::dwViewMatrix, 64, mat_bytes);
        if (mat_bytes.length() != 64) return;

        array<uint8> cb_data;
        cb_data.reserve(80);
        for (uint i = 0; i < 64; i++) cb_data.insertLast(mat_bytes[i]);
        push_float_cb(cb_data, cr);
        push_float_cb(cb_data, cg);
        push_float_cb(cb_data, cbf);
        push_float_cb(cb_data, ca);

        if (front_idx == 0) {
            custom_draw(g_shader, g_vb, cache_a, front_count, TOPO_LINE_LIST,
                        g_blend, 0, 0, 0, g_cb, cb_data, 0);
        } else {
            custom_draw(g_shader, g_vb, cache_b, front_count, TOPO_LINE_LIST,
                        g_blend, 0, 0, 0, g_cb, cb_data, 0);
        }
        custom_restore_state();
    }

}

