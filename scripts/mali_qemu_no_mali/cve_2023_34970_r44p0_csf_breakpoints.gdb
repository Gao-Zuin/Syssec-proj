set pagination off
set confirm off
set print pretty on

# Start QEMU with QEMU_GDB=1, then connect with:
#   gdb build/linux-5.10-kasan/vmlinux \
#     -x scripts/mali_qemu_no_mali/cve_2023_34970_r44p0_csf_breakpoints.gdb
target remote :1234

# Kernel-wide symbols available from vmlinux. The current kernel was built
# without full DWARF debug info, so these are mostly useful as coarse barriers.
# Install them through mali_34970_trace_cancel_barrier so batch gdb gets
# commands for every hit instead of stopping on a bare breakpoint.

# After mali_kbase.ko is loaded, generate and paste the add-symbol-file command:
#   scripts/mali_qemu_no_mali/mali_kbase_gdb_symbols_from_log.sh <qemu-log>
#
# Then install the Mali-specific breakpoints by running:
#   mali_34970_breaks
define mali_34970_breaks
  break delete_queue
  break kcpu_queue_process_worker
  break kbase_kcpu_jit_allocate_finish
  commands
    silent
    printf "hit kbase_kcpu_jit_allocate_finish\n"
    bt 8
    continue
  end
end

define mali_34970_trace_lifecycle
  break delete_queue
  commands
    silent
    printf "\n[34970-gdb] delete_queue hit\n"
    bt 8
    continue
  end

  break kcpu_queue_process_worker
  commands
    silent
    printf "\n[34970-gdb] kcpu_queue_process_worker hit\n"
    bt 8
    continue
  end

  break kbase_kcpu_jit_allocate_finish
  commands
    silent
    printf "\n[34970-gdb] kbase_kcpu_jit_allocate_finish hit\n"
    bt 8
    continue
  end
end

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

  # Avoid a global kfree breakpoint here. Without DWARF type info it cannot be
  # filtered cheaply and it drowns the trace in unrelated kernel frees. Use the
  # driver breadcrumb "delete free" line for the queue object's final kfree.
end
