namespace schema_dumper {

    const string SIG_REGISTER = "48 89 05 ? ? ? ? 4C 8D 0D ? ? ? ? 33 C0";

    uint64 g_singleton_slot = 0;
    uint64 g_last_singleton = 0;

    uint64 read_i32_at(proc_t &in proc, uint64 addr) {
        int32 v = proc.r32(addr);
        return uint64(int64(v));
    }

    uint64 resolve_singleton_slot() {
        if (globals::schemasystem_base == 0 || globals::schemasystem_size == 0)
            return 0;

        proc_t proc = ref_process(globals::target_process);
        uint64 hit = proc.find_code_pattern(globals::schemasystem_base, globals::schemasystem_size, SIG_REGISTER);
        if (hit == 0) {
            proc.deref();
            return 0;
        }

        int32 disp = proc.r32(hit + 3);
        proc.deref();

        uint64 slot = hit + 7 + uint64(int64(disp));
        if (slot < globals::schemasystem_base) return 0;
        if (slot - globals::schemasystem_base >= globals::schemasystem_size) return 0;
        return slot;
    }

    uint64 read_singleton() {
        if (g_singleton_slot == 0)
            g_singleton_slot = resolve_singleton_slot();
        if (g_singleton_slot == 0) return 0;
        return globals::process.proc.ru64(g_singleton_slot);
    }

    void probe_type_scopes(uint64 sys, dictionary &out result) {
        result.set("scope_count", int64(0));
        result.set("scope_vec_off", int64(-1));

        for (uint off = 0x100; off <= 0x400; off += 8) {
            uint64 ptr = globals::process.proc.ru64(sys + off);
            if (ptr == 0) continue;
            int32 count = globals::process.proc.r32(sys + off + 8);
            if (count <= 0 || count > 256) continue;

            uint64 first = globals::process.proc.ru64(ptr);
            if (first == 0) continue;
            uint64 first_vt = globals::process.proc.ru64(first);
            if (first_vt == 0) continue;

            result.set("scope_vec_off", int64(off));
            result.set("scope_count", int64(count));
            result.set("scope_first", int64(first));
            result.set("scope_first_vt", int64(first_vt));
            return;
        }
    }

    string scope_module_name(uint64 scope) {
        for (uint off = 0x8; off <= 0x40; off += 8) {
            uint64 sp = globals::process.proc.ru64(scope + off);
            if (sp == 0) continue;
            string s = globals::process.proc.rs(sp, 96);
            if (s.length() < 3 || s.length() > 90) continue;
            bool ok = true;
            for (uint i = 0; i < s.length(); i++) {
                uint8 c = uint8(s[i]);
                if (c < 0x20 || c > 0x7E) { ok = false; break; }
            }
            if (ok) return s;

            string inline_s = globals::process.proc.rs(scope + off, 96);
            if (inline_s.length() >= 3 && inline_s.length() <= 90) return inline_s;
        }
        return "";
    }

    void dump_now() {
        if (globals::schemasystem_base == 0) {
            notifications::create_error("schemasystem.dll not resolved");
            return;
        }

        uint64 slot = resolve_singleton_slot();
        if (slot == 0) {
            notifications::create_error("schema sig miss");
            log_console("[schema] sig " + SIG_REGISTER + " not found in schemasystem.dll");
            return;
        }

        g_singleton_slot = slot;
        uint64 sys = globals::process.proc.ru64(slot);
        g_last_singleton = sys;
        if (sys == 0) {
            notifications::create_error("CSchemaSystem* null");
            log_console("[schema] singleton slot @ 0x" + formatUInt(slot, "0H", 0) + " reads null (schema not yet initialized?)");
            return;
        }

        uint64 vt = globals::process.proc.ru64(sys);
        log_console("[schema] singleton slot @ 0x" + formatUInt(slot, "0H", 0));
        log_console("[schema] CSchemaSystem*    = 0x" + formatUInt(sys, "0H", 0));
        log_console("[schema] vtable            = 0x" + formatUInt(vt, "0H", 0));

        dictionary info;
        probe_type_scopes(sys, info);
        int64 svc = 0; info.get("scope_count", svc);
        int64 svo = -1; info.get("scope_vec_off", svo);

        if (svo < 0) {
            return;
        }

        int64 first = 0; info.get("scope_first", first);
        int64 first_vt = 0; info.get("scope_first_vt", first_vt);
        log_console("[schema] scope_vec       = +0x" + formatUInt(uint64(svo), "0H", 0)
                  + "  count=" + formatInt(svc, "", 0)
                  + "  first=0x" + formatUInt(uint64(first), "0H", 0)
                  + "  vt=0x" + formatUInt(uint64(first_vt), "0H", 0));

        string dump_dir = globals::config_path + "\\schema-dump";
        create_directory(dump_dir);

        string summary = "# schema-dump summary\n";
        summary += "singleton_slot=0x" + formatUInt(slot, "0H", 0) + "\n";
        summary += "CSchemaSystem*=0x" + formatUInt(sys, "0H", 0) + "\n";
        summary += "vtable=0x" + formatUInt(vt, "0H", 0) + "\n";
        summary += "scope_vec_offset=0x" + formatUInt(uint64(svo), "0H", 0) + "\n";
        summary += "scope_count=" + formatInt(svc, "", 0) + "\n\n";

        uint64 vec_base = globals::process.proc.ru64(sys + uint64(svo));
        int32 nscopes = int32(svc);
        int written = 0;
        for (int i = 0; i < nscopes && i < 128; i++) {
            uint64 scope = globals::process.proc.ru64(vec_base + uint64(i) * 8);
            if (scope == 0) continue;
            string mod = scope_module_name(scope);
            summary += "scope[" + formatInt(i, "", 0) + "] = 0x" + formatUInt(scope, "0H", 0) + "  " + mod + "\n";
            written++;
        }

        string out_path = dump_dir + "\\_summary.txt";
        create_file(out_path, summary);

        log_console("[schema] wrote " + out_path + "  (" + formatInt(written, "", 0) + " scopes)");
        notifications::create_success("schema summary: " + formatInt(written, "", 0) + " scopes");
    }
}


