enum EAttachmentFailure {
    ATTACH_FAILURE_NONE = 0,
    ATTACH_FAILURE_PROCESS = 1,
    ATTACH_FAILURE_MODULE = 2
}

class CAttachment {
    uint pid;
    uint64 peb;
    uint64 module_base;
    uint64 module_size;
    proc_t proc;
    string proc_name;
    string module_name;
    EAttachmentFailure failure_reason;

    string failure_reason_name() {
        if (failure_reason == ATTACH_FAILURE_PROCESS)
            return "process reference/liveness failure";
        if (failure_reason == ATTACH_FAILURE_MODULE)
            return "main-module lookup failure";
        return "none";
    }

    bool attach(const string &in target_proc, const string &in target_module = "") {
        pid = 0;
        peb = 0;
        module_base = 0;
        module_size = 0;
        failure_reason = ATTACH_FAILURE_NONE;
        proc_name = target_proc;
        module_name = target_module.length() > 0 ? target_module : target_proc;

        proc = process::reference(target_proc);
        if (!process::is_alive(proc)) {
            failure_reason = ATTACH_FAILURE_PROCESS;
            process::dereference(proc);
            return false;
        }

        pid = process::get_pid(proc);
        peb = process::get_peb(proc);

        if (!process::get_module(proc, module_name, module_base, module_size)) {
            failure_reason = ATTACH_FAILURE_MODULE;
            process::dereference(proc);
            return false;
        }

        return true;
    }

    void detach() {
        if (process::is_alive(proc))
            process::dereference(proc);
    }
}