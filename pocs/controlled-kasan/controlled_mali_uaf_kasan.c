#include <linux/init.h>
#include <linux/kernel.h>
#include <linux/module.h>
#include <linux/slab.h>

struct controlled_mali_region {
	u64 gpu_va;
	u32 flags;
	u8 payload[64];
};

static int __init controlled_mali_uaf_init(void)
{
	struct controlled_mali_region *region;
	volatile u8 observed;

	pr_info("controlled_mali_uaf: loading controlled Mali-style UAF proof\n");
	pr_info("controlled_mali_uaf: this is a lab proof module, not a portable exploit\n");

	region = kzalloc(sizeof(*region), GFP_KERNEL);
	if (!region)
		return -ENOMEM;

	region->gpu_va = 0x7fffff000000ULL;
	region->flags = 0x28663;
	region->payload[0] = 0x41;

	pr_info("controlled_mali_uaf: allocated fake region %px gpu_va=0x%llx\n",
		region, region->gpu_va);
	kfree(region);
	pr_info("controlled_mali_uaf: freed fake region, now touching stale pointer for KASAN\n");

	observed = region->payload[0];
	pr_info("controlled_mali_uaf: stale byte=%u\n", observed);

	return -EFAULT;
}

static void __exit controlled_mali_uaf_exit(void)
{
	pr_info("controlled_mali_uaf: unloaded\n");
}

module_init(controlled_mali_uaf_init);
module_exit(controlled_mali_uaf_exit);

MODULE_LICENSE("GPL");
MODULE_AUTHOR("MaliGPU lab");
MODULE_DESCRIPTION("Controlled Mali-style UAF KASAN proof for classroom demos");
