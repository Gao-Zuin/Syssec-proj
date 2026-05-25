# Log Index

This directory is grouped by purpose so reproduction evidence is easier to
find and older exploratory runs do not mix with the current r44p0 CSF path.

## Layout

- `build/`
  - Mali driver module build logs.
  - Includes Bifrost r44p0/r44p1 and Valhall r44p0 no-Mali builds.

- `smoke/`
  - Basic QEMU/no-Mali boot and module-load smoke tests.
  - Use these when checking whether the kernel, initramfs, and `mali_kbase.ko`
    can load before looking at a CVE-specific run.

- `cve-2021-28663/r25p0/`
  - r25p0 Bifrost CVE-2021-28663 ioctl/mmap path logs.
  - These prove the r25p0 no-Mali environment and `/dev/mali0` path run, but
    they are not the current CVE-2023-34970 CSF mainline.

- `cve-2022-38181/r32p1/`
  - Reserved for CVE-2022-38181 r32p1 trigger/stress logs.

- `cve-2023-34970/bifrost-r44p0-uapi/`
  - Early Bifrost r44p0 UAPI exploration logs.
  - Useful as historical context, but the current mainline moved to Valhall
    r44p0 CSF/KCPU/JIT.

- `cve-2023-34970/valhall-r44p0-uapi/`
  - Early Valhall r44p0 UAPI exploration before the focused CSF runner.

- `cve-2023-34970/valhall-r44p0-csf/`
  - Current mainline reproduction logs for the real r44p0 CSF/KCPU/JIT path.
  - Important files:
    - `qemu-cve-2023-34970-valhall-r44p0-csf-pending-delete-alloc-worker-cancel-w2-i8.log`
      records the strongest current natural-UAPI result: stable WARN in the
      real driver path, no natural KASAN UAF in no-Mali/x86.
    - `qemu-cve-2023-34970-valhall-r44p0-csf-pending-delete-wait-w2-i8.log`
      is the control case showing the opposite queue deletion order normalizes
      the pending allocation.

- Root-level `qemu-cve-2023-34970-valhall-r37p0-csf-*.log`
  - r37p0 CSF/KCPU shared-workqueue exploration logs.
  - Important local files from the current lab state:
    - `qemu-cve-2023-34970-valhall-r37p0-csf-fence-delete-race-genstage-baseline-w2-i8.log`
      is the natural baseline: no KASAN, fence callback removal succeeds.
    - `qemu-cve-2023-34970-valhall-r37p0-csf-fence-delete-race-skipremove-cbdelay50ms-canceldelay50ms-w1-i4.log`
      is mechanism validation only: debug-only skip-remove/delay triggers a
      KASAN UAF and must not be described as a natural CVE reproduction.
  - These logs are generated artifacts and are intentionally not committed.

- Root-level `qemu-cve-2023-34970-valhall-r44p0-csf-fence-delete-race-*.log`
  - r44p0 fence/delete comparison logs.
  - Important local files from the current lab state:
    - `qemu-cve-2023-34970-valhall-r44p0-csf-fence-delete-race-latesignal50ms-natural-w1-i4.log`
      shows natural callback removal in r44p0.
    - `qemu-cve-2023-34970-valhall-r44p0-csf-fence-delete-race-skipremove-latesignal50ms-w1-i2.log`
      is debug-only mechanism validation.
  - These logs are generated artifacts and are intentionally not committed.

- `controlled/34970-shaped/`
  - Lab-only CVE-2023-34970-shaped fake cred demo logs.
  - This demonstrates the shaped lifecycle, KASAN catching a controlled UAF,
    and fake credential-like fields changing from 1000 to 0.
  - It does not modify real credentials.

- `controlled/34970-driver-uaf/`
  - Older controlled 34970 UAF experiments that used driver/lab hooks.
  - Keep separate from the current natural-UAPI Valhall CSF logs.

- `controlled/kasan/`
  - Generic controlled kernel KASAN UAF proof logs.

- `controlled/gup/`
  - Controlled imported user buffer / read-only page / GUP permission handling
    test logs.

## Quick Greps

Current r44p0 CSF path:

```bash
rg -n '34970-csf|BUG: KASAN|WARNING: CPU|kbase_kcpu_jit_allocate_finish|kcpu delete|kcpu worker' \
  logs/cve-2023-34970/valhall-r44p0-csf
```

34970-shaped lab demo:

```bash
rg -n '34970-shaped-demo|BUG: KASAN|fake cred|proof insmod status' \
  logs/controlled/34970-shaped
```

All KASAN evidence:

```bash
rg -n 'BUG: KASAN|slab-use-after-free|use-after-free' logs
```
