namespace globals {
    string target_process = "deadlock.exe";
    CAttachment process;

    uint64 game_base = 0;
    uint64 game_size = 0;
    uint64 engine2_base = 0;
    uint64 engine2_size = 0;
    uint64 schemasystem_base = 0;
    uint64 schemasystem_size = 0;

    uint64 client_base = 0;
    uint64 client_size = 0;

    uint64 hwnd;
    string username;

    string config_path = "configs\\firstlock";

    uint8 menu_alpha = 255;
    float menu_scale = 1.0f;

    array<uint64> fonts(EFont::COUNT);
}

