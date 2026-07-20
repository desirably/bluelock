namespace gui {
    CWindow window;
    float open_anim = 0.0f;

    namespace config_tab {
        CListBox@ config_list;
        CTextInput@ config_name;
    }

    void create_legit(CTab@ tab) {
        tab.create_container("aim", 1, 0, "legit.aim");
        tab.create_container("other", 2, 0, "legit.other");
    }

    void create_visuals(CTab@ tab) {
        auto enemies = tab.create_container("enemies", 1, 0, "visuals.enemies");
        @gui::config::visuals::enemies_master = enemies.create_keybind("enemies master switch", 0, EKeybindMode::TOGGLE, true);
        @gui::config::visuals::vis_check = enemies.create_checkbox("vis check", false);
        @gui::config::visuals::box_esp = enemies.create_checkbox("box esp", false);
        @gui::config::visuals::box_esp_color_visible = enemies.create_colorpicker("box visible", color_t(160, 255, 110, 255));
        gui::config::visuals::box_esp_color_visible.set_visible(function() { return gui::config::visuals::box_esp !is null && gui::config::visuals::box_esp.get(); });
        @gui::config::visuals::box_esp_color_occluded = enemies.create_colorpicker("box occluded", color_t(255, 110, 110, 255));
        gui::config::visuals::box_esp_color_occluded.set_visible(function() { return gui::config::visuals::box_esp !is null && gui::config::visuals::box_esp.get(); });
        @gui::config::visuals::name_esp = enemies.create_checkbox("name esp", false);
        @gui::config::visuals::name_esp_color = enemies.create_colorpicker("name color", color_t(255, 255, 255, 255));
        gui::config::visuals::name_esp_color.set_visible(function() { return gui::config::visuals::name_esp !is null && gui::config::visuals::name_esp.get(); });
        @gui::config::visuals::health_esp = enemies.create_checkbox("health esp", false);
        @gui::config::visuals::health_esp_color = enemies.create_colorpicker("health color", color_t(110, 220, 110, 255));
        gui::config::visuals::health_esp_color.set_visible(function() { return gui::config::visuals::health_esp !is null && gui::config::visuals::health_esp.get(); });
        @gui::config::visuals::skeleton_esp = enemies.create_checkbox("skeleton esp", false);
        @gui::config::visuals::skeleton_esp_color_visible = enemies.create_colorpicker("skeleton visible", color_t(160, 255, 110, 255));
        gui::config::visuals::skeleton_esp_color_visible.set_visible(function() { return gui::config::visuals::skeleton_esp !is null && gui::config::visuals::skeleton_esp.get(); });
        @gui::config::visuals::skeleton_esp_color_occluded = enemies.create_colorpicker("skeleton occluded", color_t(255, 110, 110, 255));
        gui::config::visuals::skeleton_esp_color_occluded.set_visible(function() { return gui::config::visuals::skeleton_esp !is null && gui::config::visuals::skeleton_esp.get(); });
        @gui::config::visuals::ammo_esp = enemies.create_checkbox("ammo esp", false);
        @gui::config::visuals::ammo_esp_color = enemies.create_colorpicker("ammo color", color_t(82, 131, 168, 255));
        gui::config::visuals::ammo_esp_color.set_visible(function() { return gui::config::visuals::ammo_esp !is null && gui::config::visuals::ammo_esp.get(); });
        @gui::config::visuals::active_weapon_esp = enemies.create_checkbox("active weapon esp", false);
        @gui::config::visuals::active_weapon_esp_color = enemies.create_colorpicker("active weapon color", color_t(255, 255, 255, 255));
        gui::config::visuals::active_weapon_esp_color.set_visible(function() { return gui::config::visuals::active_weapon_esp !is null && gui::config::visuals::active_weapon_esp.get(); });
        @gui::config::visuals::inventory_esp = enemies.create_checkbox("inventory esp", false);

        tab.create_container("world", 2);
        tab.create_container("self", 2);
    }

    namespace visuals {
        bool enemies_master_active() {
            if (gui::config::visuals::enemies_master is null) return false;
            return gui::config::visuals::enemies_master.is_active_or_unbound();
        }
        bool vis_check_active() {
            if (!enemies_master_active()) return false;
            if (gui::config::visuals::vis_check is null) return false;
            return gui::config::visuals::vis_check.get();
        }
        bool box_esp_active() {
            if (!enemies_master_active()) return false;
            if (gui::config::visuals::box_esp is null) return false;
            return gui::config::visuals::box_esp.get();
        }
        bool name_esp_active() {
            if (!enemies_master_active()) return false;
            if (gui::config::visuals::name_esp is null) return false;
            return gui::config::visuals::name_esp.get();
        }
        bool health_esp_active() {
            if (!enemies_master_active()) return false;
            if (gui::config::visuals::health_esp is null) return false;
            return gui::config::visuals::health_esp.get();
        }
        bool skeleton_esp_active() {
            if (!enemies_master_active()) return false;
            if (gui::config::visuals::skeleton_esp is null) return false;
            return gui::config::visuals::skeleton_esp.get();
        }
        bool ammo_esp_active() {
            if (!enemies_master_active()) return false;
            if (gui::config::visuals::ammo_esp is null) return false;
            return gui::config::visuals::ammo_esp.get();
        }
        bool active_weapon_esp_active() {
            if (!enemies_master_active()) return false;
            if (gui::config::visuals::active_weapon_esp is null) return false;
            return gui::config::visuals::active_weapon_esp.get();
        }
        bool inventory_esp_active() {
            if (!enemies_master_active()) return false;
            if (gui::config::visuals::inventory_esp is null) return false;
            return gui::config::visuals::inventory_esp.get();
        }
    }

    namespace legit {
        bool aim_master_active() {
            if (gui::config::legit::aim_master is null) return false;
            return gui::config::legit::aim_master.is_active_or_unbound();
        }
        bool aim_assist_strength_active() {
            if (!aim_master_active()) return false;
            if (gui::config::legit::aim_assist_strength is null) return false;
            return gui::config::legit::aim_assist_strength.get();
        }
        int aim_assist_strength_value() {
            if (!aim_assist_strength_active()) return 0;
            if (gui::config::legit::aim_assist_strength_value is null) return 0;
            return gui::config::legit::aim_assist_strength_value.get();
        }
    }

    void create_misc(CTab@ tab) {
        auto settings = tab.create_container("settings", 1, 0, "misc.settings");
        @gui::config::settings::menu_key = settings.create_keybind("menu toggle", 0x2D, EKeybindMode::TOGGLE, true);
        gui::config::settings::menu_key.register_hotkey("menu");

        auto extras = tab.create_container("extras", 2, 0, "misc.extras");
        @gui::config::misc::debug_logger = extras.create_checkbox("debug logger", false);
    }

    void create_configs(CTab@ tab) {
        auto cfg_container = tab.create_container("configs", 1);

        @gui::config_tab::config_list = cfg_container.create_listbox("config list", false, 150, true);

        cfg_container.create_button("save", function() {
            array<string> sel = gui::config_tab::config_list.get_selected_strings();
            if (sel.length() == 0) { notifications::create_error("no config selected"); return; }
            gui::config_system::save(sel[0]);
            notifications::create_success("config saved: " + sel[0]);
        });

        cfg_container.create_button("export", function() {
            array<string> sel = gui::config_tab::config_list.get_selected_strings();
            if (sel.length() == 0) { notifications::create_error("no config selected"); return; }
            string json;
            if (!read_file(gui::config_system::base_path + "\\" + sel[0] + ".cfg", json)) { notifications::create_error("failed to read config"); return; }
            copy_to_clipboard(json);
            notifications::create_success("config exported to clipboard");
        });

        cfg_container.create_button("load", function() {
            array<string> sel = gui::config_tab::config_list.get_selected_strings();
            if (sel.length() == 0) { notifications::create_error("no config selected"); return; }
            gui::config_system::load(sel[0]);
            notifications::create_success("config loaded: " + sel[0]);
        });

        cfg_container.create_button("delete", function() {
            array<string> sel = gui::config_tab::config_list.get_selected_strings();
            if (sel.length() == 0) { notifications::create_error("no config selected"); return; }
            gui::config_system::remove(sel[0]);
            gui::config_system::refresh_listbox(gui::config_tab::config_list);
            notifications::create_success("config deleted: " + sel[0]);
        });

        @gui::config_tab::config_name = cfg_container.create_text_input("config name", "", "enter name...", 32);

        cfg_container.create_button("create", function() {
            string name = gui::config_tab::config_name.get();
            if (name.length() == 0) { notifications::create_error("enter a config name"); return; }
            gui::config_system::save(name);
            gui::config_system::refresh_listbox(gui::config_tab::config_list);
            gui::config_tab::config_name.value = "";
            notifications::create_success("config created: " + name);
        });

        cfg_container.create_button("import", function() {
            string clip;
            copy_from_clipboard(clip);
            if (clip.length() == 0) { notifications::create_error("clipboard is empty"); return; }
            string name = gui::config_tab::config_name.get();
            if (name.length() == 0) { notifications::create_error("enter a config name"); return; }
            create_file(gui::config_system::base_path + "\\" + name + ".cfg", clip);
            gui::config_system::refresh_listbox(gui::config_tab::config_list);
            gui::config_tab::config_name.value = "";
            notifications::create_success("config imported: " + name);
            gui::config_system::load(name);
        });

        gui::config_system::refresh_listbox(gui::config_tab::config_list);
    }

    void initialize(const string &in title, vector2 size) {
        vector2 vp = window::get_viewport();
        vector2 pos = vector2((vp.x - size.x) / 2, (vp.y - size.y) / 2);
        window = CWindow(title, pos, size);

        gui::config_system::initialize();
        identity::initialize();

        if (!does_file_exist(gui::config_system::base_path + "\\.initialized")) {
            notifications::create_persistent("welcome to bluepill. x to dismiss");
            notifications::create("press 'insert' to toggle menu state");
            create_file(gui::config_system::base_path + "\\.initialized", "");
        } else {
            notifications::create("bluepill loaded");
        }

        create_legit(window.create_tab("legit"));
        create_visuals(window.create_tab("visuals"));
        create_misc(window.create_tab("miscellaneous"));
        create_configs(window.create_tab("configs"));
        if (does_file_exist(gui::config_system::base_path + "\\default.cfg")) {
            gui::config_system::load("default");
            notifications::create("default config loaded");
        }
    }

    void tick() {
        window.tick();
    }

    void update() {
        float target = gui::config::settings::menu_key.is_active() ? 1.0f : 0.0f;
        open_anim = lerp(open_anim, target, 0.13f);
        if (open_anim < 0.01f) open_anim = 0.0f;
        if (open_anim > 0.99f) open_anim = 1.0f;
        globals::menu_alpha = uint8(255 * smoothstep(0.0f, 1.0f, open_anim));

        if (gui::config::settings::menu_key.is_active()) {
            window.update();
        }
    }

    void render() {
        if (open_anim <= 0.0f) return;

        float cx = window.position.x + window.size.x / 2;
        float cy = window.position.y + window.size.y / 2;
        float anim_w = window.size.x * open_anim;
        float anim_h = window.size.y * open_anim;
        float anim_x = cx - anim_w / 2;
        float anim_y = cy - anim_h / 2;

        renderer::rect::draw_glow(vector2(anim_x, anim_y), vector2(anim_w, anim_h), gui::colors::glow.scaled(), 4.0f, 4);

        clip_push(int(anim_x), int(anim_y), int(anim_w), int(anim_h));
        window.render();
        clip_pop();

        if (open_anim > 0.5f)
            window.render_popups();
    }
}

