enum EUserRole {
    USER,
    BETA,
    DEVELOPER
}

namespace identity {
    EUserRole role = EUserRole::USER;

    dictionary roles;

    void initialize() {
        roles.set("blex", EUserRole::DEVELOPER);

        roles.set("", EUserRole::BETA);
        roles.set("", EUserRole::BETA);
        roles.set("", EUserRole::BETA);
        roles.set("", EUserRole::BETA);
        roles.set("", EUserRole::BETA);
        roles.set("", EUserRole::BETA);
        roles.set("", EUserRole::BETA);
        roles.set("", EUserRole::BETA);


        int r;
        if (roles.get(globals::username, r))
            role = EUserRole(r);
    }

    string get_role_name() {
        switch (role) {
            case EUserRole::DEVELOPER: return "dev";
            case EUserRole::BETA: return "beta";
        }
        return "";
    }

    color_t get_role_color() {
        switch (role) {
            case EUserRole::DEVELOPER: return color_t(52, 158, 235, 155);
            case EUserRole::BETA: return color_t(255, 255, 255, 125);
        }
        return gui::colors::text_active;
    }
}


