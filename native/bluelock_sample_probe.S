.intel_syntax noprefix
.text
.globl bluelock_sample_trampoline
.extern bluelock_shared_state
.extern bluelock_sample_resume
.extern g_in_flight
.extern g_loop_writer

.equ ORIGINAL_RSP, 0xC0
.equ ORIGINAL_RCX, 0xA8
.equ PUBLISHED_INDEX, 8
.equ PUBLISHED_GENERATION, 12
.equ LOOP_INVOCATIONS, 640
.equ LOOP_R15_NONZERO, 648
.equ LOOP_DROPPED, 656
.equ LOOP_SEQUENCE, 664
.equ LOOP_INDEX, 668
.equ LOOP_COUNT, 672
.equ LOOP_R15_GATE, 676
.equ LOOP_RECORD, 680
.equ LOOP_STAGING, 688
.equ LOOP_ORIGINAL_RSP, 696
.equ LOOP_ENTRY_RCX, 704
.equ LOOP_SNAPSHOT_ENABLED, 712
.equ LOOP_PUBLISHED_INDEX, 716
.equ LOOP_TARGET_PITCH, 720
.equ LOOP_TARGET_YAW, 724

// Leaf observation probe for client RVA 0x1613C88. It deliberately does not
// call, dereference game pointers, wait, spin, allocate, or mutate a snapshot.
bluelock_sample_trampoline:
    pushfq
    lock inc dword ptr [rip+g_in_flight]
    push rax
    push rcx
    push rdx
    push r8
    push r9
    push r10
    push r11
    sub rsp, 0x80
    movdqu [rsp+0x00], xmm0
    movdqu [rsp+0x10], xmm1
    movdqu [rsp+0x20], xmm2
    movdqu [rsp+0x30], xmm3
    movdqu [rsp+0x40], xmm4
    movdqu [rsp+0x50], xmm5

    lea r10, [rip+bluelock_shared_state]
    lock inc qword ptr [r10+LOOP_INVOCATIONS]
    movzx eax, r15b
    test al, al
    jz .try_writer
    lock inc qword ptr [r10+LOOP_R15_NONZERO]

.try_writer:
    // One CAS is the complete private-writer admission attempt.
    xor eax, eax
    mov ecx, 1
    lock cmpxchg dword ptr [rip+g_loop_writer], ecx
    jnz .writer_admission_failed

    // EAX must contain the sequence value loaded from memory: cmpxchg uses
    // EAX as its comparison operand, while ECX contains the odd replacement.
    mov eax, dword ptr [r10+LOOP_SEQUENCE]
    test al, 1
    jnz .writer_busy
    lea ecx, [eax+1]
    lock cmpxchg dword ptr [r10+LOOP_SEQUENCE], ecx
    jnz .writer_busy

    // Only register/context values proven by the loop are captured. In
    // particular, rdi and r13 are recorded as pointers but never dereferenced.
    mov dword ptr [r10+LOOP_INDEX], r14d
    xor ecx, ecx
    movzx eax, r15b
    mov dword ptr [r10+LOOP_R15_GATE], eax
    mov dword ptr [r10+LOOP_COUNT], ecx
    mov qword ptr [r10+LOOP_RECORD], rdi
    mov qword ptr [r10+LOOP_STAGING], r13
    lea rdx, [rsp+ORIGINAL_RSP]
    mov qword ptr [r10+LOOP_ORIGINAL_RSP], rdx
    mov rcx, qword ptr [rsp+ORIGINAL_RCX]
    mov qword ptr [r10+LOOP_ENTRY_RCX], rcx

    // Best-effort read of the already-published shared snapshot only; no game
    // pointer is touched. Read generation before index, copy one validated slot
    // into scratch, then use mfence and reread both publication words. The
    // bounded retry is deliberately finite; coherence failure is zero telemetry
    // and is not a loop_dropped event (that counter is ownership failures only).
    mov r11d, 3
.snapshot_retry:
    mov eax, dword ptr [r10+PUBLISHED_GENERATION]
    mov r9d, dword ptr [r10+PUBLISHED_INDEX]
    cmp r9d, 1
    ja .snapshot_zero
    mov edx, r9d
    imul edx, edx, 12
    lea r8, [r10+16+rdx]
    mov ecx, dword ptr [r8]
    mov dword ptr [rsp+0x60], ecx
    mov ecx, dword ptr [r8+4]
    mov dword ptr [rsp+0x64], ecx
    mov ecx, dword ptr [r8+8]
    mov dword ptr [rsp+0x68], ecx
    // mfence supplies the reader-side ordering before publication is rechecked.
    mfence
    cmp eax, dword ptr [r10+PUBLISHED_GENERATION]
    jne .snapshot_retry_failed
    cmp r9d, dword ptr [r10+PUBLISHED_INDEX]
    jne .snapshot_retry_failed
    mov ecx, dword ptr [rsp+0x60]
    mov dword ptr [r10+LOOP_SNAPSHOT_ENABLED], ecx
    mov dword ptr [r10+LOOP_PUBLISHED_INDEX], r9d
    mov ecx, dword ptr [rsp+0x64]
    mov dword ptr [r10+LOOP_TARGET_PITCH], ecx
    mov ecx, dword ptr [rsp+0x68]
    mov dword ptr [r10+LOOP_TARGET_YAW], ecx
    jmp .publish_done

.snapshot_retry_failed:
    dec r11d
    jnz .snapshot_retry

.snapshot_zero:
    xor ecx, ecx
    mov dword ptr [r10+LOOP_SNAPSHOT_ENABLED], ecx
    mov dword ptr [r10+LOOP_PUBLISHED_INDEX], ecx
    mov dword ptr [r10+LOOP_TARGET_PITCH], ecx
    mov dword ptr [r10+LOOP_TARGET_YAW], ecx

.publish_done:
    mov ecx, dword ptr [r10+LOOP_SEQUENCE]
    inc ecx
    mov dword ptr [r10+LOOP_SEQUENCE], ecx
    xor eax, eax
    xchg dword ptr [rip+g_loop_writer], eax
    jmp .restore

.writer_admission_failed:
    // Admission failed: this invocation never owned g_loop_writer.
    lock inc qword ptr [r10+LOOP_DROPPED]
    jmp .restore

.writer_busy:
    // Sequence busy/CAS failure occurs after admission, so release ownership.
    // Snapshot coherence failures intentionally do not reach this counter.
    lock inc qword ptr [r10+LOOP_DROPPED]
    xor eax, eax
    xchg dword ptr [rip+g_loop_writer], eax

.restore:
    movdqu xmm0, [rsp+0x00]
    movdqu xmm1, [rsp+0x10]
    movdqu xmm2, [rsp+0x20]
    movdqu xmm3, [rsp+0x30]
    movdqu xmm4, [rsp+0x40]
    movdqu xmm5, [rsp+0x50]
    add rsp, 0x80
    pop r11
    pop r10
    pop r9
    pop r8
    pop rdx
    pop rcx
    pop rax
    lock dec dword ptr [rip+g_in_flight]
    popfq
    mov rsi, qword ptr [rsp+0x30]
    jmp qword ptr [rip+bluelock_sample_resume]

.section .drectve
.ascii " -export:bluelock_sample_trampoline"
.ascii " -export:g_loop_writer"
.ascii " -export:g_in_flight"
