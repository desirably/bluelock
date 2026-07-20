bool g_debug_logger_last = false;

string hexs(uint64 v) { return "0x" + formatUInt(v, "H", 0); }

void dump_debug_snapshot() {
    log_console("---- firstlock debug snapshot ----");
    log_console("proc alive        : " + (process::is_alive(globals::process.proc) ? "1" : "0"));
    log_console("deadlock.exe      : base=" + hexs(globals::game_base) + " size=" + hexs(globals::game_size));
    log_console("engine2.dll       : base=" + hexs(globals::engine2_base) + " size=" + hexs(globals::engine2_size));
    log_console("schemasystem.dll  : base=" + hexs(globals::schemasystem_base) + " size=" + hexs(globals::schemasystem_size));
    log_console("client.dll        : base=" + hexs(globals::client_base) + " size=" + hexs(globals::client_size));

    log_console("dwEntityList      : +" + hexs(deadlock::offsets::dwEntityList));
    log_console("dwLocalPlayerPawn : +" + hexs(deadlock::offsets::dwLocalPlayerPawn));
    log_console("dwViewMatrix      : +" + hexs(deadlock::offsets::dwViewMatrix));
    log_console("dwGameRules       : +" + hexs(deadlock::offsets::dwGameRules));

    if (globals::engine2_base != 0) {
        uint64 ent_singleton = globals::process.proc.ru64(globals::engine2_base + deadlock::offsets::dwEntityList);
        log_console("CGameEntitySystem*: " + hexs(ent_singleton) + " (engine2+" + hexs(deadlock::offsets::dwEntityList) + ")");
        if (ent_singleton != 0) {
            uint64 chunk0 = globals::process.proc.ru64(ent_singleton + deadlock::offsets::entity_list_first_chunk);
            log_console("first_chunk       : " + hexs(chunk0));
        }
    }

    if (globals::schemasystem_base != 0) {
        uint64 slot = schema_dumper::resolve_singleton_slot();
        log_console("schema slot       : " + hexs(slot));
        if (slot != 0) {
            uint64 sys = globals::process.proc.ru64(slot);
            log_console("CSchemaSystem*    : " + hexs(sys));
        }
    }
    log_console("---------------------------------");
}

void on_render(int id, int data_index) {
    set_thread_to_highest_priority();
    cursor::update();
    gui::tick();
    gui::update();
    notifications::update();

    if (gui::config::misc::debug_logger !is null) {
        bool cur = gui::config::misc::debug_logger.get();
        if (cur != g_debug_logger_last) {
            if (cur) {
                notifications::create_success("debug logger enabled");
                dump_debug_snapshot();
            } else {
                notifications::create_error("debug logger disabled");
            }
            g_debug_logger_last = cur;
        }
    }

    deadlock_aim::run();

    deadlock_esp::run();

    deadlock_wireframe::render();

    watermark::render();

    gui::render();
    notifications::render();
}




