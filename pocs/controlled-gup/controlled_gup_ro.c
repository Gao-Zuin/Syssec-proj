#include <linux/fs.h>
#include <linux/init.h>
#include <linux/kernel.h>
#include <linux/miscdevice.h>
#include <linux/mm.h>
#include <linux/module.h>
#include <linux/sched/mm.h>
#include <linux/uaccess.h>

#define CONTROLLED_GUP_IOC_MAGIC 'g'
#define CONTROLLED_GUP_IOC_TEST _IOWR(CONTROLLED_GUP_IOC_MAGIC, 1, struct controlled_gup_request)

struct controlled_gup_request {
	__u64 user_addr;
	__u64 length;
	__s64 pin_read_ret;
	__s64 pin_write_ret;
};

static long controlled_gup_pin_one(unsigned long addr, unsigned int flags)
{
	struct page *page = NULL;
	long ret;

	mmap_read_lock(current->mm);
	ret = get_user_pages_remote(current->mm, addr, 1, flags, &page, NULL, NULL);
	mmap_read_unlock(current->mm);

	if (ret == 1 && page)
		put_page(page);

	return ret;
}

static long controlled_gup_ioctl(struct file *file, unsigned int cmd,
				 unsigned long arg)
{
	struct controlled_gup_request req;
	unsigned long addr;

	if (cmd != CONTROLLED_GUP_IOC_TEST)
		return -ENOTTY;

	if (copy_from_user(&req, (void __user *)arg, sizeof(req)))
		return -EFAULT;

	if (!req.user_addr || req.length == 0)
		return -EINVAL;

	addr = (unsigned long)req.user_addr;
	req.pin_read_ret = controlled_gup_pin_one(addr, 0);
	req.pin_write_ret = controlled_gup_pin_one(addr, FOLL_WRITE);

	pr_info("controlled_gup_ro: addr=0x%lx len=%llu read_pin=%lld write_pin=%lld\n",
		addr, req.length, req.pin_read_ret, req.pin_write_ret);

	if (copy_to_user((void __user *)arg, &req, sizeof(req)))
		return -EFAULT;

	return 0;
}

static const struct file_operations controlled_gup_fops = {
	.owner = THIS_MODULE,
	.unlocked_ioctl = controlled_gup_ioctl,
#ifdef CONFIG_COMPAT
	.compat_ioctl = controlled_gup_ioctl,
#endif
};

static struct miscdevice controlled_gup_miscdev = {
	.minor = MISC_DYNAMIC_MINOR,
	.name = "controlled_gup_ro",
	.fops = &controlled_gup_fops,
	.mode = 0666,
};

static int __init controlled_gup_init(void)
{
	pr_info("controlled_gup_ro: loading read-only page GUP permission selftest\n");
	return misc_register(&controlled_gup_miscdev);
}

static void __exit controlled_gup_exit(void)
{
	misc_deregister(&controlled_gup_miscdev);
	pr_info("controlled_gup_ro: unloaded\n");
}

module_init(controlled_gup_init);
module_exit(controlled_gup_exit);

MODULE_LICENSE("GPL");
MODULE_AUTHOR("MaliGPU lab");
MODULE_DESCRIPTION("Controlled get_user_pages FOLL_WRITE permission selftest");
