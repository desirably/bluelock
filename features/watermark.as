namespace watermark {
    vector2 pos = vector2(10, 10);
    bool dragging = false;
    vector2 drag_offset = vector2(0, 0);

    int cached_fps = 0;
    uint64 fps_last_update = 0;
    const uint64 FPS_UPDATE_INTERVAL_MS = 500;

    string pad2(int v) {
        if (v < 10) return "0" + v;
        return "" + v;
    }

    string get_time_string() {
        dictionary@ dt = get_datetime();
        if (dt is null) return "--:--:--";
        int64 hh = 0, mm = 0, ss = 0;
        dt.get("hour", hh);
        dt.get("minute", mm);
        dt.get("second", ss);
        return pad2(int(hh)) + ":" + pad2(int(mm)) + ":" + pad2(int(ss));
    }

    string get_fps_string() {
        uint64 now = get_tickcount64();
        if (cached_fps == 0 || now - fps_last_update >= FPS_UPDATE_INTERVAL_MS) {
            cached_fps = int(get_fps());
            fps_last_update = now;
        }
        return "" + cached_fps + " fps";
    }

    void handle_drag(float w, float h) {
        if (cursor::m1_pressed && !dragging) {
            if (cursor::is_hovered(pos, vector2(w, h))) {
                dragging = true;
                drag_offset = cursor::pos() - pos;
            }
        }

        if (!cursor::m1_down) {
            dragging = false;
            return;
        }

        if (dragging) {
            vector2 vp = window::get_viewport();
            float nx = cursor::x - drag_offset.x;
            float ny = cursor::y - drag_offset.y;
            if (nx < 0) nx = 0;
            if (ny < 0) ny = 0;
            if (nx + w > vp.x) nx = vp.x - w;
            if (ny + h > vp.y) ny = vp.y - h;
            pos = vector2(nx, ny);
        }
    }

    void render() {
        if (gui::config::misc::hud_elements is null) return;

        array<string> parts;
        if (gui::config::misc::hud_elements.get(0)) parts.insertLast("bluelock.as");
        if (gui::config::misc::hud_elements.get(1)) parts.insertLast("rtt: --ms");
        if (gui::config::misc::hud_elements.get(2)) parts.insertLast(get_fps_string());
        if (gui::config::misc::hud_elements.get(3)) parts.insertLast(get_time_string());

        if (parts.length() == 0) {
            dragging = false;
            return;
        }

        string text = "";
        for (uint i = 0; i < parts.length(); i++) {
            if (i > 0) text += "  |  ";
            text += parts[i];
        }

        vector2 text_size = renderer::text::get_size(text, EFont::BRICOLAGE);
        float pad_x = 8;
        float pad_y = 4;
        float accent_h = 2;
        float box_w = text_size.x + pad_x * 2;
        float box_h = text_size.y + pad_y * 2 + accent_h;

        handle_drag(box_w, box_h);

        renderer::rect::draw_filled_rounded(
            pos,
            vector2(box_w, accent_h + 2),
            gui::colors::accent_primary,
            3.0f,
            RR_TOP_LEFT | RR_TOP_RIGHT
        );

        renderer::rect::draw_filled_rounded(
            vector2(pos.x, pos.y + accent_h),
            vector2(box_w, box_h - accent_h),
            gui::colors::background_secondary,
            3.0f,
            RR_BOTTOM_LEFT | RR_BOTTOM_RIGHT
        );

        renderer::rect::draw(
            pos,
            vector2(box_w, box_h),
            gui::colors::border,
            1.0f,
            3.0f,
            RR_TOP_LEFT | RR_TOP_RIGHT | RR_BOTTOM_LEFT | RR_BOTTOM_RIGHT
        );

        renderer::text::draw_shadowed(
            text,
            vector2(pos.x + pad_x, pos.y + accent_h + pad_y),
            gui::colors::text_active,
            gui::colors::outline,
            EFont::BRICOLAGE
        );
    }
}

