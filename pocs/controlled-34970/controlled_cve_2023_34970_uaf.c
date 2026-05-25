#include <linux/init.h>
#include <linux/kernel.h>
#include <linux/module.h>
#include <linux/slab.h>
#include <linux/types.h>

struct controlled_34970_backing {
	u64 gpu_va;
	u32 nr_pages;
	u32 state;
	u8 payload[96];
};

struct controlled_34970_gpu_op {
	u64 operation_id;
	struct controlled_34970_backing *validated_backing;
};

static int __init controlled_34970_init(void)
{
	struct controlled_34970_gpu_op *op;
	struct controlled_34970_backing *backing;

	pr_info("controlled_34970: loading r44p0 controlled UAF trigger\n");
	pr_info("controlled_34970: lab-only KASAN proof, no privilege change or exploit payload\n");

	op = kzalloc(sizeof(*op), GFP_KERNEL);
	if (!op)
		return -ENOMEM;

	/*
	 * Allocate a small fake backing object to stand in for GPU-visible memory
	 * that has already passed earlier validation.
	 */
	backing = kzalloc(sizeof(*backing), GFP_KERNEL);
	if (!backing) {
		kfree(op);
		return -ENOMEM;
	}

	backing->gpu_va = 0x7fff44000000ULL;
	backing->nr_pages = 1;
	backing->state = 0x34970;
	backing->payload[0] = 0x44;

	/*
	 * Simulate a GPU operation keeping a reference to the validated backing.
	 * The pointer is intentionally raw so the later teardown can leave it stale.
	 */
	op->operation_id = 0x34970;
	op->validated_backing = backing;

	pr_info("controlled_34970: setup fake r44 GPU op id=0x%llx backing=%px gpu_va=0x%llx\n",
		op->operation_id, backing, backing->gpu_va);
	pr_info("controlled_34970: validation complete; op now carries backing pointer\n");

	/*
	 * Model the CPU-side teardown winning the race and freeing backing memory
	 * while the fake GPU completion path still believes the pointer is usable.
	 */
	kfree(backing);
	pr_info("controlled_34970: CPU teardown freed backing while fake GPU op still references it\n");
	pr_info("controlled_34970: completing fake GPU op and writing stale backing for KASAN\n");

	/*
	 * This stale write is the intended observation point. With KASAN enabled
	 * and kasan_multi_shot/noabort behavior, the kernel reports the UAF and
	 * then allows the module init path to continue for cleaner log collection.
	 */
	op->validated_backing->payload[0] = 0x70;

	pr_info("controlled_34970: KASAN noabort allowed execution to continue after stale write\n");
	kfree(op);

	return 0;
}

static void __exit controlled_34970_exit(void)
{
	pr_info("controlled_34970: unloaded\n");
}

module_init(controlled_34970_init);
module_exit(controlled_34970_exit);

MODULE_LICENSE("GPL");
MODULE_AUTHOR("MaliGPU lab");
MODULE_DESCRIPTION("Controlled CVE-2023-34970-style r44p0 UAF KASAN proof");
