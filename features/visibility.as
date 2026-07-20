namespace deadlock_vis
{
    atomic_int32 g_state;
    string       g_opt_path;

    int STATE_IDLE    = 0;
    int STATE_LOADING = 1;
    int STATE_READY   = 2;
    int STATE_FAILED  = 3;

    array<float> g_tri;
    uint g_tri_count  = 0;
    uint g_mesh_count = 0;

    array<float> g_node_min;
    array<float> g_node_max;
    array<int>   g_node_lc;
    array<int>   g_node_rc;
    array<uint8> g_node_leaf;
    array<int>   g_tri_idx;
    uint g_node_count = 0;

    uint g_queries_frame = 0;
    uint g_hits_frame    = 0;
    uint g_queries_last  = 0;
    uint g_hits_last     = 0;

    uint64 g_load_t0     = 0;

    void frame_begin()
    {
        g_queries_last  = g_queries_frame;
        g_hits_last     = g_hits_frame;
        g_queries_frame = 0;
        g_hits_frame    = 0;
    }

    void frame_end() {}

    bool is_loaded()  { return g_state.load() == STATE_READY;  }
    bool is_loading() { return g_state.load() == STATE_LOADING; }
    bool has_failed() { return g_state.load() == STATE_FAILED; }
    int  load_state() { return g_state.load(); }
    uint tri_count()  { return g_tri_count;  }
    uint node_count() { return g_node_count; }

    void get_stats(uint &out queries, uint &out hits)
    {
        queries = g_queries_last;
        hits    = g_hits_last;
    }

    int STATE_UNKNOWN  = 0;
    int STATE_VISIBLE  = 1;
    int STATE_OCCLUDED = 2;

    bool initialize(const string &in path)
    {
        g_opt_path = path;
        g_tri.resize(0);
        g_tri_count  = 0;
        g_mesh_count = 0;
        g_node_count = 0;
        g_state.store(STATE_IDLE);

        bool dbg = (gui::config::misc::debug_logger !is null && gui::config::misc::debug_logger.get());

        if (!does_file_exist(path))
        {
            if (dbg) log("[vis] .opt not found at '" + path + "' -- vischeck will fall through to STATE_VISIBLE. Run vphys_to_opt.py.");
            g_state.store(STATE_FAILED);
            return false;
        }

        g_state.store(STATE_LOADING);
        g_load_t0 = get_tickcount64();
        if (dbg) log("[vis] async loader queued for '" + path + "' -- UI stays responsive; per-frame log will show progress");

        int cb = register_callback(loader_worker, 0, 0);
        if (cb == 0)
        {
            log_error("[vis] register_callback failed for loader_worker");
            g_state.store(STATE_FAILED);
            return false;
        }
        return true;
    }


    void loader_worker(int callback_id, int data_index)
    {
        unregister_callback(callback_id);
        set_thread_to_lowest_priority();

        bool dbg = (gui::config::misc::debug_logger !is null && gui::config::misc::debug_logger.get());

        uint64 t0 = get_tickcount64();
        if (dbg) log("[vis] loader thread starting file read (" + g_opt_path + ")");

        array<uint8> data;
        if (!read_file_binary(g_opt_path, data))
        {
            log_error("[vis] read_file_binary failed for " + g_opt_path);
            g_state.store(STATE_FAILED);
            return;
        }
        uint64 t1 = get_tickcount64();
        if (dbg) log("[vis] loader: read " + data.length() + " bytes in " + (t1 - t0) + "ms; parsing tris...");

        if (!parse_opt(data))
        {
            log_error("[vis] parse_opt failed for " + g_opt_path);
            g_state.store(STATE_FAILED);
            return;
        }
        uint64 t2 = get_tickcount64();
        if (dbg) log("[vis] loader: parsed " + g_tri_count + " tris across " + g_mesh_count + " meshes in " + (t2 - t1) + "ms; building BVH...");

        data.resize(0);

        build_bvh();
        uint64 t3 = get_tickcount64();

        if (dbg)
            log("[vis] loaded '" + g_opt_path + "' meshes=" + g_mesh_count
                + " tris=" + g_tri_count + " nodes=" + g_node_count
                + " (read=" + (t1 - t0) + "ms parse=" + (t2 - t1) + "ms build=" + (t3 - t2) + "ms total=" + (t3 - t0) + "ms)");

        g_state.store(STATE_READY);
    }


    uint64 read_u64(const array<uint8> &in d, uint off)
    {
        return uint64(d[off])
             | (uint64(d[off+1]) << 8)
             | (uint64(d[off+2]) << 16)
             | (uint64(d[off+3]) << 24)
             | (uint64(d[off+4]) << 32)
             | (uint64(d[off+5]) << 40)
             | (uint64(d[off+6]) << 48)
             | (uint64(d[off+7]) << 56);
    }

    float read_f32(const array<uint8> &in d, uint off)
    {
        uint bits = uint(d[off])
                  | (uint(d[off+1]) << 8)
                  | (uint(d[off+2]) << 16)
                  | (uint(d[off+3]) << 24);
        return bits_to_float(bits);
    }

    bool parse_opt(const array<uint8> &in data)
    {
        uint total = data.length();
        if (total < 8)
        {
            log_error("[vis] .opt too small (" + total + " bytes)");
            return false;
        }

        uint off = 0;
        uint64 num_meshes = read_u64(data, off); off += 8;
        if (num_meshes == 0 || num_meshes > 500000)
        {
            log_error("[vis] .opt num_meshes bad: " + num_meshes);
            return false;
        }
        g_mesh_count = uint(num_meshes);

        uint64 total_tris = 0;
        {
            uint scan = off;
            for (uint64 m = 0; m < num_meshes; m++)
            {
                if (scan + 8 > total) { log_error("[vis] eof at mesh header"); return false; }
                uint64 nt = read_u64(data, scan); scan += 8;
                total_tris += nt;
                uint64 skip = nt * 36;
                if (scan + uint(skip) > total) { log_error("[vis] eof in tri body"); return false; }
                scan += uint(skip);
            }
        }
        if (total_tris > 5000000)
        {
            log_error("[vis] .opt total_tris huge: " + total_tris);
            return false;
        }
        g_tri.resize(uint(total_tris) * 9);
        g_tri_count = uint(total_tris);

        uint tri_w = 0;
        for (uint64 m = 0; m < num_meshes; m++)
        {
            uint64 nt = read_u64(data, off); off += 8;
            for (uint64 t = 0; t < nt; t++)
            {
                for (uint c = 0; c < 9; c++)
                {
                    g_tri[tri_w++] = read_f32(data, off);
                    off += 4;
                }
            }
        }
        return true;
    }

    void tri_bounds(int ti, float &out mnx, float &out mny, float &out mnz,
                            float &out mxx, float &out mxy, float &out mxz)
    {
        uint b = uint(ti) * 9;
        float ax = g_tri[b+0], ay = g_tri[b+1], az = g_tri[b+2];
        float bx = g_tri[b+3], by = g_tri[b+4], bz = g_tri[b+5];
        float cx = g_tri[b+6], cy = g_tri[b+7], cz = g_tri[b+8];
        mnx = ax < bx ? ax : bx; if (cx < mnx) mnx = cx;
        mny = ay < by ? ay : by; if (cy < mny) mny = cy;
        mnz = az < bz ? az : bz; if (cz < mnz) mnz = cz;
        mxx = ax > bx ? ax : bx; if (cx > mxx) mxx = cx;
        mxy = ay > by ? ay : by; if (cy > mxy) mxy = cy;
        mxz = az > bz ? az : bz; if (cz > mxz) mxz = cz;
    }

    float tri_centroid_axis(int ti, int axis)
    {
        uint b = uint(ti) * 9;
        if (axis == 0) return (g_tri[b+0] + g_tri[b+3] + g_tri[b+6]) * (1.0f/3.0f);
        if (axis == 1) return (g_tri[b+1] + g_tri[b+4] + g_tri[b+7]) * (1.0f/3.0f);
        return (g_tri[b+2] + g_tri[b+5] + g_tri[b+8]) * (1.0f/3.0f);
    }

    int alloc_node()
    {
        int id = int(g_node_count);
        g_node_count++;
        return id;
    }

    void partition_median(int lo, int hi, int mid, int axis)
    {
        int l = lo;
        int h = hi - 1;
        while (l < h)
        {
            int pivot_i = g_tri_idx[(l + h) / 2];
            float piv = tri_centroid_axis(pivot_i, axis);
            int i = l;
            int j = h;
            while (i <= j)
            {
                while (tri_centroid_axis(g_tri_idx[i], axis) < piv) i++;
                while (tri_centroid_axis(g_tri_idx[j], axis) > piv) j--;
                if (i <= j)
                {
                    int t = g_tri_idx[i];
                    g_tri_idx[i] = g_tri_idx[j];
                    g_tri_idx[j] = t;
                    i++;
                    j--;
                }
            }
            if (mid <= j) h = j;
            else if (mid >= i) l = i;
            else break;
        }
    }

    int build_recursive(int lo, int hi)
    {
        int nid = alloc_node();

        float mnx, mny, mnz, mxx, mxy, mxz;
        tri_bounds(g_tri_idx[lo], mnx, mny, mnz, mxx, mxy, mxz);
        for (int i = lo + 1; i < hi; i++)
        {
            float tmnx, tmny, tmnz, tmxx, tmxy, tmxz;
            tri_bounds(g_tri_idx[i], tmnx, tmny, tmnz, tmxx, tmxy, tmxz);
            if (tmnx < mnx) mnx = tmnx;
            if (tmny < mny) mny = tmny;
            if (tmnz < mnz) mnz = tmnz;
            if (tmxx > mxx) mxx = tmxx;
            if (tmxy > mxy) mxy = tmxy;
            if (tmxz > mxz) mxz = tmxz;
        }
        uint mb = uint(nid) * 3;
        g_node_min[mb+0] = mnx; g_node_min[mb+1] = mny; g_node_min[mb+2] = mnz;
        g_node_max[mb+0] = mxx; g_node_max[mb+1] = mxy; g_node_max[mb+2] = mxz;

        int count = hi - lo;
        if (count <= 8)
        {
            g_node_leaf[nid] = 1;
            g_node_lc[nid]   = lo;
            g_node_rc[nid]   = count;
            return nid;
        }

        int axis = 0;
        float ex = mxx - mnx;
        float ey = mxy - mny;
        float ez = mxz - mnz;
        if (ey > ex && ey >= ez) axis = 1;
        else if (ez > ex && ez >= ey) axis = 2;

        int mid = (lo + hi) / 2;
        partition_median(lo, hi, mid, axis);

        int lc = build_recursive(lo, mid);
        int rc = build_recursive(mid, hi);
        g_node_leaf[nid] = 0;
        g_node_lc[nid]   = lc;
        g_node_rc[nid]   = rc;
        return nid;
    }

    void build_bvh()
    {
        g_tri_idx.resize(g_tri_count);
        for (uint i = 0; i < g_tri_count; i++) g_tri_idx[i] = int(i);

        uint cap = g_tri_count > 8 ? (g_tri_count / 2 + 64) : 64;
        g_node_min.resize(cap * 3);
        g_node_max.resize(cap * 3);
        g_node_lc.resize(cap);
        g_node_rc.resize(cap);
        g_node_leaf.resize(cap);
        g_node_count = 0;

        if (g_tri_count == 0) return;
        build_recursive(0, int(g_tri_count));

        g_node_min.resize(g_node_count * 3);
        g_node_max.resize(g_node_count * 3);
        g_node_lc.resize(g_node_count);
        g_node_rc.resize(g_node_count);
        g_node_leaf.resize(g_node_count);
    }

    bool ray_aabb(float ox, float oy, float oz,
                  float inv_dx, float inv_dy, float inv_dz, float tmax,
                  float mnx, float mny, float mnz, float mxx, float mxy, float mxz)
    {
        float tx1 = (mnx - ox) * inv_dx;
        float tx2 = (mxx - ox) * inv_dx;
        float ty1 = (mny - oy) * inv_dy;
        float ty2 = (mxy - oy) * inv_dy;
        float tz1 = (mnz - oz) * inv_dz;
        float tz2 = (mxz - oz) * inv_dz;

        float tmin = tx1 < tx2 ? tx1 : tx2;
        float tmxa = tx1 > tx2 ? tx1 : tx2;
        float tmn2 = ty1 < ty2 ? ty1 : ty2;
        float tmx2 = ty1 > ty2 ? ty1 : ty2;
        float tmn3 = tz1 < tz2 ? tz1 : tz2;
        float tmx3 = tz1 > tz2 ? tz1 : tz2;

        if (tmn2 > tmin) tmin = tmn2;
        if (tmn3 > tmin) tmin = tmn3;
        if (tmx2 < tmxa) tmxa = tmx2;
        if (tmx3 < tmxa) tmxa = tmx3;

        if (tmxa < 0.0f) return false;
        if (tmin > tmxa) return false;
        if (tmin > tmax) return false;
        return true;
    }

    bool moller_trumbore(float ox, float oy, float oz,
                         float dx, float dy, float dz, float tmax, int ti)
    {
        uint b = uint(ti) * 9;
        float v0x = g_tri[b+0], v0y = g_tri[b+1], v0z = g_tri[b+2];
        float v1x = g_tri[b+3], v1y = g_tri[b+4], v1z = g_tri[b+5];
        float v2x = g_tri[b+6], v2y = g_tri[b+7], v2z = g_tri[b+8];

        float e1x = v1x - v0x, e1y = v1y - v0y, e1z = v1z - v0z;
        float e2x = v2x - v0x, e2y = v2y - v0y, e2z = v2z - v0z;

        float px = dy * e2z - dz * e2y;
        float py = dz * e2x - dx * e2z;
        float pz = dx * e2y - dy * e2x;

        float det = e1x * px + e1y * py + e1z * pz;
        if (abs(det) < 1e-8f) return false;
        float inv_det = 1.0f / det;

        float tx = ox - v0x;
        float ty = oy - v0y;
        float tz = oz - v0z;

        float u = (tx * px + ty * py + tz * pz) * inv_det;
        if (u < 0.0f || u > 1.0f) return false;

        float qx = ty * e1z - tz * e1y;
        float qy = tz * e1x - tx * e1z;
        float qz = tx * e1y - ty * e1x;

        float v = (dx * qx + dy * qy + dz * qz) * inv_det;
        if (v < 0.0f || u + v > 1.0f) return false;

        float t = (e2x * qx + e2y * qy + e2z * qz) * inv_det;
        if (t < 1e-4f || t > tmax) return false;
        return true;
    }

    uint g_dbg_nodes = 0;
    uint g_dbg_leaves = 0;
    uint g_dbg_tri_tests = 0;

    bool raycast(float ox, float oy, float oz, float dx, float dy, float dz, float tmax)
    {
        g_dbg_nodes = 0;
        g_dbg_leaves = 0;
        g_dbg_tri_tests = 0;

        if (g_node_count == 0) return false;

        if (ox != ox || oy != oy || oz != oz) return false;
        if (dx != dx || dy != dy || dz != dz) return false;
        if (tmax != tmax || tmax <= 0.0f) return false;

        float dlen2 = dx*dx + dy*dy + dz*dz;
        if (dlen2 < 1e-8f) return false;

        int node_max = int(g_node_count);
        int tri_idx_max = int(g_tri_idx.length());

        float inv_dx = (abs(dx) > 1e-8f) ? (1.0f / dx) : 1.0e30f;
        float inv_dy = (abs(dy) > 1e-8f) ? (1.0f / dy) : 1.0e30f;
        float inv_dz = (abs(dz) > 1e-8f) ? (1.0f / dz) : 1.0e30f;

        array<int> stack;
        stack.reserve(64);
        stack.insertLast(0);

        while (stack.length() > 0)
        {
            int nid = int(stack[stack.length() - 1]);
            stack.removeLast();

            if (nid < 0 || nid >= node_max) continue;

            uint mb = uint(nid) * 3;
            float nmnx = g_node_min[mb+0], nmny = g_node_min[mb+1], nmnz = g_node_min[mb+2];
            float nmxx = g_node_max[mb+0], nmxy = g_node_max[mb+1], nmxz = g_node_max[mb+2];

            if (!ray_aabb(ox, oy, oz, inv_dx, inv_dy, inv_dz, tmax,
                          nmnx, nmny, nmnz, nmxx, nmxy, nmxz)) continue;
            g_dbg_nodes++;

            if (g_node_leaf[nid] != 0)
            {
                g_dbg_leaves++;
                int first = g_node_lc[nid];
                int cnt   = g_node_rc[nid];
                if (first < 0 || cnt <= 0) continue;
                if (first >= tri_idx_max) continue;
                int end = first + cnt;
                if (end > tri_idx_max) end = tri_idx_max;
                for (int i = first; i < end; i++)
                {
                    int ti = g_tri_idx[i];
                    g_dbg_tri_tests++;
                    if (moller_trumbore(ox, oy, oz, dx, dy, dz, tmax, ti)) return true;
                }
            }
            else
            {
                int lc = g_node_lc[nid];
                int rc = g_node_rc[nid];
                if (lc >= 0 && lc < node_max) stack.insertLast(lc);
                if (rc >= 0 && rc < node_max) stack.insertLast(rc);
            }
        }
        return false;
    }

    int g_diag_count = 0;
    uint g_hitcount_total = 0;
    uint g_hitcount_hits = 0;
    uint64 g_hitcount_t0 = 0;

    int query(const vector3 &in from, const vector3 &in to)
    {
        if (g_state.load() != STATE_READY) return STATE_VISIBLE;

        if (from.x != from.x || from.y != from.y || from.z != from.z) return STATE_VISIBLE;
        if (to.x != to.x || to.y != to.y || to.z != to.z) return STATE_VISIBLE;

        g_queries_frame++;

        double dx = to.x - from.x;
        double dy = to.y - from.y;
        double dz = to.z - from.z;
        double len = sqrt(dx*dx + dy*dy + dz*dz);
        if (len < 1e-4 || len > 1.0e6) return STATE_VISIBLE;
        double inv_len = 1.0 / len;
        double rdx = dx * inv_len;
        double rdy = dy * inv_len;
        double rdz = dz * inv_len;

        bool hit = raycast(float(from.x), float(from.y), float(from.z),
                           float(rdx), float(rdy), float(rdz),
                           float(len));
        uint real_nodes = g_dbg_nodes;
        uint real_leaves = g_dbg_leaves;
        uint real_tri_tests = g_dbg_tri_tests;

        if (g_diag_count < 3)
        {
            g_diag_count++;
            bool dbg = (gui::config::misc::debug_logger !is null && gui::config::misc::debug_logger.get());
            if (dbg)
                log("[vis] q#" + g_diag_count + " from=(" + from.x + ", " + from.y + ", " + from.z + ") -> (" + to.x + ", " + to.y + ", " + to.z + ") len=" + len + " hit=" + (hit ? 1 : 0) + " nodes=" + real_nodes + " leaves=" + real_leaves + " tri_tests=" + real_tri_tests);

            if (g_diag_count == 1)
            {
                float wmnx = g_node_min[0], wmny = g_node_min[1], wmnz = g_node_min[2];
                float wmxx = g_node_max[0], wmxy = g_node_max[1], wmxz = g_node_max[2];
                if (dbg)
                    log("[vis] world bounds: min=(" + wmnx + ", " + wmny + ", " + wmnz + ") max=(" + wmxx + ", " + wmxy + ", " + wmxz + ") tri_count=" + g_tri_count + " nodes=" + g_node_count);

                bool down_hit = raycast(float(from.x), float(from.y), 25000.0f,
                                        0.0f, 0.0f, -1.0f, 50000.0f);
                if (dbg) log("[vis] TEST straight-down hit=" + (down_hit ? 1 : 0) + " nodes=" + g_dbg_nodes + " tri_tests=" + g_dbg_tri_tests);

                bool up_hit = raycast(float(from.x), float(from.y), -20000.0f,
                                      0.0f, 0.0f, 1.0f, 50000.0f);
                if (dbg) log("[vis] TEST straight-up hit=" + (up_hit ? 1 : 0) + " nodes=" + g_dbg_nodes + " tri_tests=" + g_dbg_tri_tests);

                bool hx_pos = raycast(float(from.x), float(from.y), float(from.z),  1.0f, 0.0f, 0.0f, 50000.0f);
                if (dbg) log("[vis] TEST +X hit=" + (hx_pos ? 1 : 0) + " nodes=" + g_dbg_nodes + " tri_tests=" + g_dbg_tri_tests);
                bool hx_neg = raycast(float(from.x), float(from.y), float(from.z), -1.0f, 0.0f, 0.0f, 50000.0f);
                if (dbg) log("[vis] TEST -X hit=" + (hx_neg ? 1 : 0) + " nodes=" + g_dbg_nodes + " tri_tests=" + g_dbg_tri_tests);
                bool hy_pos = raycast(float(from.x), float(from.y), float(from.z), 0.0f,  1.0f, 0.0f, 50000.0f);
                if (dbg) log("[vis] TEST +Y hit=" + (hy_pos ? 1 : 0) + " nodes=" + g_dbg_nodes + " tri_tests=" + g_dbg_tri_tests);
                bool hy_neg = raycast(float(from.x), float(from.y), float(from.z), 0.0f, -1.0f, 0.0f, 50000.0f);
                if (dbg) log("[vis] TEST -Y hit=" + (hy_neg ? 1 : 0) + " nodes=" + g_dbg_nodes + " tri_tests=" + g_dbg_tri_tests);

                float d45 = 0.7071068f;
                bool hd1 = raycast(float(from.x), float(from.y), float(from.z),  d45,  d45, 0.0f, 50000.0f);
                if (dbg) log("[vis] TEST +X+Y hit=" + (hd1 ? 1 : 0) + " nodes=" + g_dbg_nodes + " tri_tests=" + g_dbg_tri_tests);
                bool hd2 = raycast(float(from.x), float(from.y), float(from.z), -d45,  d45, 0.0f, 50000.0f);
                if (dbg) log("[vis] TEST -X+Y hit=" + (hd2 ? 1 : 0) + " nodes=" + g_dbg_nodes + " tri_tests=" + g_dbg_tri_tests);
            }
        }


        {
            uint64 now = get_tickcount64();
            g_hitcount_total++;
            if (hit) g_hitcount_hits++;
            if (now - g_hitcount_t0 >= 2000)
            {
                bool dbg = (gui::config::misc::debug_logger !is null && gui::config::misc::debug_logger.get());
                if (dbg && g_hitcount_total > 0)
                    log("[vis] rolling 2s: queries=" + g_hitcount_total + " hits=" + g_hitcount_hits + " (" + (g_hitcount_total > 0 ? (100 * g_hitcount_hits / g_hitcount_total) : 0) + "%)");
                g_hitcount_total = 0;
                g_hitcount_hits = 0;
                g_hitcount_t0 = now;
            }
        }

        if (hit)
        {
            g_hits_frame++;
            return STATE_OCCLUDED;
        }
        return STATE_VISIBLE;
    }

    bool query_from_eye(const vector3 &in eye, const vector3 &in target)
    {
        return query(eye, target) == STATE_VISIBLE;
    }
}



