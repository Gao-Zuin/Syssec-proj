set pagination off
set confirm off
set print pretty on

# This script intentionally does not run "target remote". It is meant for
# attaching after QEMU's gdbstub is known to be listening and after the
# mali_kbase.ko section addresses have been collected from the QEMU log.

define mali_34970_trace_cancel_barrier
  break delete_queue
  commands
    silent
    printf "\n[34970-gdb] delete_queue hit\n"
    printf "  kctx(rdi)=%p id(rsi)=%u\n", $rdi, $rsi
    bt 8
    continue
  end

  break kbase_kcpu_jit_allocate_finish
  commands
    silent
    printf "\n[34970-gdb] kbase_kcpu_jit_allocate_finish hit\n"
    printf "  queue(rdi)=%p cmd(rsi)=%p\n", $rdi, $rsi
    bt 8
    continue
  end

  break kcpu_queue_process_worker
  commands
    silent
    printf "\n[34970-gdb] kcpu_queue_process_worker hit\n"
    printf "  work(rdi)=%p\n", $rdi
    bt 8
    continue
  end

  break cancel_work_sync
  commands
    silent
    printf "\n[34970-gdb] cancel_work_sync hit\n"
    printf "  work(rdi)=%p\n", $rdi
    bt 8
    continue
  end
end
