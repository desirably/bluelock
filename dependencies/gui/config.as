namespace gui {
    namespace colors {
        color_t background_primary = color_t(18, 18, 18, 255);
        color_t background_secondary = color_t(24, 24, 24, 255);
        color_t accent_primary = color_t(52, 158, 235, 255);
        color_t accent_secondary = color_t(20, 100, 180, 255);
        color_t text_active = color_t(255, 255, 255, 255);
        color_t text_inactive = color_t(140, 140, 140, 255);
        color_t text_hover = color_t(200, 200, 200, 255);
        color_t outline = color_t(0, 0, 0, 255);
        color_t border = color_t(60, 60, 60, 255);
        color_t glow = color_t(0, 0, 0, 80);
        color_t copied_color = color_t(255, 255, 255, 255);
    }

    namespace config {
        namespace misc {
            CSliderInt@ some_value;
            CCheckbox@ some_bool;
            CCheckbox@ debug_logger;
            CMultiSelect@ hud_elements;
        }

        namespace settings {
            CKeybind@ menu_key;
        }

        namespace combat {
            CKeybind@     aim_master;
            CSliderFloat@ aim_fov;
            CCheckbox@    aim_fov_draw;
            CColorPicker@ aim_fov_color;
            CSliderFloat@ aim_smooth;
            CDropdown@    aim_smooth_curve;
            CMultiSelect@ aim_hitgroups;
            CMultiSelect@ aim_priority;
            CCheckbox@    aim_vis_gate;
            CSliderFloat@ aim_max_dist;
            CSliderFloat@ aim_target_delay;
            CKeybind@     silent_aim_key;
        }

        namespace visuals {
            CKeybind@     enemies_master;
            CCheckbox@    vis_check;
            CCheckbox@    box_esp;
            CDropdown@    box_esp_style;
            CColorPicker@ box_esp_color_visible;
            CColorPicker@ box_esp_color_occluded;
            CCheckbox@    distance_esp;
            CColorPicker@ distance_esp_color;
            CCheckbox@    name_esp;
            CColorPicker@ name_esp_color;
            CCheckbox@    health_esp;
            CColorPicker@ health_esp_color;
            CCheckbox@    dynamic_health_esp;
            CCheckbox@    skeleton_esp;
            CColorPicker@ skeleton_esp_color_visible;
            CColorPicker@ skeleton_esp_color_occluded;
            CCheckbox@    ammo_esp;
            CColorPicker@ ammo_esp_color;
            CCheckbox@    active_weapon_esp;
            CColorPicker@ active_weapon_esp_color;
            CCheckbox@    inventory_esp;

            CCheckbox@    wireframe;
            CColorPicker@ wireframe_color;
            CCheckbox@    wireframe_rainbow;
            CSliderInt@   wireframe_density;
            CSliderInt@   wireframe_alpha;
        }
    }
}


