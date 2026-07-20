class CWindow {
    string title;
    vector2 position;
    vector2 size;
    vector2 min_size;
    bool dragging = false;
    bool resizing = false;
    vector2 offset;
    float resize_anchor_y = 0;
    array<CTab@> tabs;
    int active_tab = 0;

    CWindow() {}

    CWindow(const string &in _title, vector2 _position, vector2 _size) {
        title = _title;
        position = _position;
        size = _size;
        min_size = vector2(280, 240);
    }

    CTab@ create_tab(const string &in name) {
        CTab@ tab = CTab(name);
        if (tabs.length() == 0) tab.active = true;
        tabs.insertLast(tab);
        return tab;
    }

    void tick() {
        for (uint i = 0; i < tabs.length(); i++)
            tabs[i].tick();
    }

    void handle_input() {
        if (cursor::m1_pressed && !dragging && !resizing) {
            if (cursor::is_hovered(vector2(position.x + size.x - 20, position.y), vector2(20, 20))) {
                resizing = true;
                offset = cursor::pos() - vector2(position.x + size.x, position.y);
                resize_anchor_y = position.y + size.y;
            } else if (cursor::is_hovered(vector2(position.x, position.y + size.y - 30), vector2(size.x, 30))) {
                dragging = true;
                offset = cursor::pos() - position;
            }
        }

        if (!cursor::m1_down) {
            dragging = false;
            resizing = false;
            return;
        }

        vector2 vp = window::get_viewport();

        if (dragging) {
            float new_x = cursor::x - offset.x;
            float new_y = cursor::y - offset.y;
            if (new_x < 0) new_x = 0;
            if (new_y < 0) new_y = 0;
            if (new_x + size.x > vp.x) new_x = vp.x - size.x;
            if (new_y + size.y > vp.y) new_y = vp.y - size.y;
            position = vector2(new_x, new_y);
        }

        if (resizing) {
            float new_w = cursor::x - offset.x - position.x;
            float new_y = cursor::y - offset.y;
            float new_h = resize_anchor_y - new_y;
            if (new_w < min_size.x) new_w = min_size.x;
            if (new_h < min_size.y) { new_h = min_size.y; new_y = resize_anchor_y - new_h; }
            if (new_y < 0) { new_y = 0; new_h = resize_anchor_y - new_y; }
            if (position.x + new_w > vp.x) new_w = vp.x - position.x;
            position.y = new_y;
            size = vector2(new_w, new_h);
        }
    }

    float compute_tabs_total_width() {
        float total = 0;
        for (uint i = 0; i < tabs.length(); i++) {
            if (i > 0) total += 6;
            total += renderer::text::get_size(tabs[i].name, EFont::BRICOLAGE).x;
        }
        return total;
    }

    void handle_tabs() {
        if (tabs.length() == 0) return;

        float total_w = compute_tabs_total_width();
        float tab_x = position.x + size.x * 0.5f - total_w * 0.5f;
        float tab_y = position.y + size.y - 20;

        for (uint i = 0; i < tabs.length(); i++) {
            if (i > 0) tab_x += 6;
            vector2 text_size = renderer::text::get_size(tabs[i].name, EFont::BRICOLAGE);
            if (cursor::m1_pressed && cursor::is_hovered(vector2(tab_x, tab_y), text_size)) {
                for (uint j = 0; j < tabs.length(); j++)
                    tabs[j].active = false;
                tabs[i].active = true;
                active_tab = i;
            }
            tab_x += text_size.x;
        }
    }

    void update() {
        handle_input();
        handle_tabs();
        if (tabs.length() > 0)
            tabs[active_tab].update(position, size);
    }

    void render_tabs() {
        if (tabs.length() == 0) return;

        float total_w = compute_tabs_total_width();
        float tab_x = position.x + size.x * 0.5f - total_w * 0.5f;
        float tab_y = position.y + size.y - 20;

        for (uint i = 0; i < tabs.length(); i++) {
            if (i > 0) tab_x += 6;
            vector2 text_size = renderer::text::get_size(tabs[i].name, EFont::BRICOLAGE);
            bool hovered = cursor::is_hovered(vector2(tab_x, tab_y), text_size);

            color_t col = gui::colors::text_inactive.scaled();
            if (tabs[i].active)
                col = gui::colors::text_active.scaled();
            else if (hovered)
                col = gui::colors::text_hover.scaled();

            renderer::text::draw_shadowed(tabs[i].name, vector2(tab_x, tab_y), col, gui::colors::outline.scaled(), EFont::BRICOLAGE);

            if (tabs[i].active) {
                renderer::rect::draw_gradient(
                    vector2(tab_x, tab_y + text_size.y + 2),
                    vector2(text_size.x, 1),
                    gui::colors::accent_primary.scaled(), gui::colors::accent_secondary.scaled(),
                    gui::colors::accent_primary.scaled(), gui::colors::accent_secondary.scaled()
                );
            }

            tab_x += text_size.x;
        }
    }

    void render() {
        float header_h = 30;
        float header_y = position.y + size.y - header_h;

        renderer::rect::draw_filled_rounded(position, vector2(size.x, size.y - header_h), gui::colors::background_primary.scaled(), 4.0f, RR_TOP_LEFT | RR_TOP_RIGHT);
        renderer::rect::draw_filled_rounded(vector2(position.x, header_y), vector2(size.x, header_h), gui::colors::background_secondary.scaled(), 4.0f, RR_BOTTOM_LEFT | RR_BOTTOM_RIGHT);
        renderer::rect::draw(vector2(position.x + 1, position.y + 1), vector2(size.x - 2, size.y - 2), gui::colors::border.scaled(), 1.0f, 4.0f, RR_TOP_LEFT | RR_TOP_RIGHT | RR_BOTTOM_LEFT | RR_BOTTOM_RIGHT);

        renderer::line::draw(vector2(position.x + 4, header_y + 4), vector2(position.x + 4, header_y + header_h - 4), gui::colors::accent_primary.scaled());

        renderer::text::draw_outlined(title, vector2(position.x + 10, header_y + 10), gui::colors::text_active.scaled(), gui::colors::outline.scaled(), EFont::BRICOLAGE);

        render_tabs();
        if (tabs.length() > 0)
            tabs[active_tab].render(position, size);

        float rx = position.x + size.x - 4;
        float ry = position.y + 4;
        renderer::line::draw(vector2(rx - 6, ry), vector2(rx, ry + 6), gui::colors::border.scaled());
        renderer::line::draw(vector2(rx - 3, ry), vector2(rx, ry + 3), gui::colors::border.scaled());
    }

    void render_popups() {
        if (tabs.length() > 0)
            tabs[active_tab].render_popups(position, size);
    }
}




