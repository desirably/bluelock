#include "safefirstlock/dependencies/color.as"
#include "safefirstlock/dependencies/formatter.as"
#include "safefirstlock/dependencies/attachment.as"
#include "safefirstlock/dependencies/process.as"
#include "safefirstlock/dependencies/cursor.as"
#include "safefirstlock/dependencies/window.as"
#include "safefirstlock/dependencies/thread.as"
#include "safefirstlock/dependencies/fonts/bricolage.as"
#include "safefirstlock/dependencies/renderer.as"

#include "safefirstlock/dependencies/gui/identity.as"
#include "safefirstlock/dependencies/gui/notifications.as"

#include "safefirstlock/dependencies/gui/elements/bundled.as"
#include "safefirstlock/dependencies/gui/elements/slider_int.as"
#include "safefirstlock/dependencies/gui/elements/slider_float.as"
#include "safefirstlock/dependencies/gui/elements/keybind.as"
#include "safefirstlock/dependencies/gui/elements/dropdown.as"
#include "safefirstlock/dependencies/gui/elements/multiselect.as"
#include "safefirstlock/dependencies/gui/elements/text_input.as"
#include "safefirstlock/dependencies/gui/elements/button.as"
#include "safefirstlock/dependencies/gui/elements/colorpicker.as"
#include "safefirstlock/dependencies/gui/elements/cogwheel.as"
#include "safefirstlock/dependencies/gui/elements/listbox.as"
#include "safefirstlock/dependencies/gui/elements/tooltip.as"
#include "safefirstlock/dependencies/gui/elements/label.as"

#include "safefirstlock/dependencies/gui/element.as"

#include "safefirstlock/dependencies/gui/containers/container.as"
#include "safefirstlock/dependencies/gui/containers/tab.as"
#include "safefirstlock/dependencies/gui/containers/window.as"

#include "safefirstlock/dependencies/gui/config.as"
#include "safefirstlock/dependencies/gui/config_system.as"

#include "safefirstlock/globals.as"
#include "safefirstlock/offsets/deadlock.as"
#include "safefirstlock/features/offset_resolver.as"
#include "safefirstlock/features/schema_dumper.as"
#include "safefirstlock/features/visibility.as"
#include "safefirstlock/features/box_esp.as"
#include "safefirstlock/features/combat/aim.as"
#include "safefirstlock/features/combat/aim_hook.as"
#include "safefirstlock/features/wireframe.as"
#include "safefirstlock/features/watermark.as"
#include "safefirstlock/gui/registration.as"
#include "safefirstlock/threads/on_render.as"

bool acquire_process(const string &in name) {
    if (!globals::process.attach(name)) {
        log_error("[!] attach failed: reason=" + globals::process.failure_reason_name()
            + " process='" + globals::process.proc_name
            + "' module='" + globals::process.module_name
            + "' pid=" + formatUInt(globals::process.pid, "", 0)
            + " peb=0x" + formatUInt(globals::process.peb, "0H", 0));
        return false;
    }

    globals::target_process = name;
    globals::game_base = globals::process.module_base;
    globals::game_size = globals::process.module_size;

    proc_t p = ref_process(name);
    bool ok = true;
    if (!p.get_module("engine2.dll", globals::engine2_base, globals::engine2_size)) {
        log_error("[!] engine2.dll not found"); ok = false;
    }
    if (!p.get_module("client.dll", globals::client_base, globals::client_size)) {
        log_error("[!] client.dll not found"); ok = false;
    }
    if (!p.get_module("schemasystem.dll", globals::schemasystem_base, globals::schemasystem_size)) {
        log_error("[!] schemasystem.dll not found"); ok = false;
    }
    p.deref();
    if (!ok) return false;

    log("[+] " + name + " | pid: " + globals::process.pid + " | base: 0x" + formatUInt(globals::game_base, "H", 16) + " | size: 0x" + formatUInt(globals::game_size, "H", 16));
    log("[+] engine2.dll      | base: 0x" + formatUInt(globals::engine2_base, "H", 16) + " | size: 0x" + formatUInt(globals::engine2_size, "H", 16));
    log("[+] client.dll       | base: 0x" + formatUInt(globals::client_base, "H", 16) + " | size: 0x" + formatUInt(globals::client_size, "H", 16));
    log("[+] schemasystem.dll | base: 0x" + formatUInt(globals::schemasystem_base, "H", 16) + " | size: 0x" + formatUInt(globals::schemasystem_size, "H", 16));
    return true;
}

int g_cb_render = 0;
int g_cb_silent = 0;

int main()
{
    if (!acquire_process("deadlock.exe"))
        return -1;

    dump_debug_snapshot();
    schema_dumper::dump_now();
    deadlock_offsets::update();
    deadlock_vis::initialize("safefirstlock/maps/citadel.opt");

    if (!deadlock_aim_hook::install())
        log_error("[!] aim_hook install failed");

    globals::hwnd = window::find_by_pid(globals::process.pid);
    if (globals::hwnd == 0)
        log_error("[!] window::find_by_pid returned 0 -- cursor tracking will be off");

    if (!renderer::fonts::initialize()) {
        log_error("[!] renderer::fonts::initialize failed");
        return -1;
    }

    gui::initialize("bluelock", vector2(640, 440));

    g_cb_render = register_callback(on_render, 0, 0, true);
    if (g_cb_render == 0) {
        log_error("[!] failed to register on_render callback");
        return -1;
    }

    g_cb_silent = register_callback(deadlock_aim::silent_writer_tick, 1, 0, false);
    if (g_cb_silent == 0)
        log_error("[!] failed to register silent_writer_tick");
    else
        log("[+] thread: silent_writer_tick interval: 1ms");

    log("[+] thread: on_render interval: 0ms");
    return 1;
}

void on_unload()
{
    if (g_cb_silent != 0) {
        unregister_callback(g_cb_silent);
        g_cb_silent = 0;
    }
    if (g_cb_render != 0) {
        unregister_callback(g_cb_render);
        g_cb_render = 0;
    }
    deadlock_aim::silent_stop();
    deadlock_aim_hook::uninstall();
    globals::process.detach();
    log("[+] script unloaded");
}


