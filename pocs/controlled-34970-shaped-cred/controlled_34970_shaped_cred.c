// SPDX-License-Identifier: GPL-2.0
/*
 * CVE-2023-34970-shaped lifecycle demo.
 *
 * This is a lab-only kernel module. It models the CSF/KCPU/JIT_ALLOC lifetime
 * shape observed in the r44p0 driver work:
 *
 *   q_wait holds a delayed JIT_FREE behind a wait
 *   q_alloc submits JIT_ALLOC and enters a pending list with blocked=1
 *   q_alloc is deleted first
 *   delete/drain reaches JIT_ALLOC finish while the command still references
 *   the deleted allocation queue
 *
 * The module deliberately does not touch real task credentials. The final
 * overwrite is applied to a private fake cred object so the demo can show the
 * UAF-to-write-primitive concept without becoming a real privilege change.
 */

#include <linux/init.h>
#include <linux/kernel.h>
#include <linux/list.h>
#include <linux/module.h>
#include <linux/slab.h>
#include <linux/string.h>
#include <linux/types.h>

struct demo_fake_cred {
	u32 uid;
	u32 gid;
	u32 euid;
	u32 egid;
	u32 suid;
	u32 sgid;
	u32 fsuid;
	u32 fsgid;
};

struct demo_kcpu_queue {
	u32 id;
	u32 pending;
	u32 cqs_wait;
	u32 deleted;
	char name[16];
};

struct demo_jit_alloc_cmd {
	struct list_head pending_node;
	struct demo_kcpu_queue *owner_queue;
	struct demo_fake_cred *lab_reuse_target;
	u64 seqno;
	u32 blocked;
	u32 requested_pages;
	u8 overwrite_byte;
};

static LIST_HEAD(demo_pending_allocs);

static void print_fake_cred(const char *tag, const struct demo_fake_cred *cred)
{
	/*
	 * Keep the fake credential state explicit in dmesg so the demo output
	 * shows that only private lab data changes, not current->cred.
	 */
	pr_info("34970-shaped-demo: %s fake cred uid=%u gid=%u euid=%u egid=%u suid=%u sgid=%u\n",
		tag, cred->uid, cred->gid, cred->euid, cred->egid,
		cred->suid, cred->sgid);
}

static void init_fake_cred(struct demo_fake_cred *cred)
{
	/*
	 * Start with a normal unprivileged-looking fake credential. This object
	 * is private module memory and is never installed into a task_struct.
	 */
	cred->uid = 1000;
	cred->gid = 1000;
	cred->euid = 1000;
	cred->egid = 1000;
	cred->suid = 1000;
	cred->sgid = 1000;
	cred->fsuid = 1000;
	cred->fsgid = 1000;
}

static void demo_pending_add(struct demo_kcpu_queue *q_alloc,
			     struct demo_jit_alloc_cmd *cmd,
			     struct demo_fake_cred *cred)
{
	/*
	 * Model kbase_jit_add_to_pending_alloc_list(): the allocation command is
	 * blocked and linked onto a pending list while still carrying its owner
	 * queue pointer. The lab_reuse_target represents the object that would
	 * have to occupy the reclaimed slot in a real exploit.
	 */
	cmd->owner_queue = q_alloc;
	cmd->lab_reuse_target = cred;
	cmd->seqno = 0x34970001ULL;
	cmd->blocked = 1;
	cmd->requested_pages = 256;
	cmd->overwrite_byte = 0;
	INIT_LIST_HEAD(&cmd->pending_node);
	list_add_tail(&cmd->pending_node, &demo_pending_allocs);

	q_alloc->pending = 1;
	pr_info("34970-shaped-demo: [3] q_alloc JIT_ALLOC entered pending-list blocked=%u queue=%px seq=0x%llx\n",
		cmd->blocked, q_alloc, cmd->seqno);
}

static void demo_fake_cred_overwrite(struct demo_jit_alloc_cmd *cmd)
{
	struct demo_fake_cred *cred = cmd->lab_reuse_target;

	/*
	 * This is the deterministic lab stand-in for heap reuse. A real exploit
	 * would need allocator grooming so a useful object overlaps the stale GPU
	 * backing. Here the target is an explicitly private fake cred object.
	 */
	memset(cred, cmd->overwrite_byte, sizeof(*cred));
	pr_info("34970-shaped-demo: [8] stale write primitive applied to fake cred only\n");
}

static void demo_finish_jit_alloc_after_delete(struct demo_jit_alloc_cmd *cmd)
{
	/*
	 * Model the vulnerable shape: finish runs after delete/drain while the
	 * JIT_ALLOC command still has blocked=1 and still points at the deleted
	 * owner queue. The owner_queue dereference below is the intentional KASAN
	 * observation point after q_alloc has been kfree()'d.
	 */
	pr_info("34970-shaped-demo: [5] finish JIT_ALLOC blocked=%u pending list still has cmd=%px\n",
		cmd->blocked, cmd);
	pr_info("34970-shaped-demo: [6] touching stale owner_queue after q_alloc free for KASAN\n");

	cmd->owner_queue->deleted = 2;
	pr_info("34970-shaped-demo: stale owner queue id=%u\n", cmd->owner_queue->id);

	demo_fake_cred_overwrite(cmd);
}

static void demo_delete_alloc_first(struct demo_kcpu_queue *q_alloc,
				    struct demo_jit_alloc_cmd *cmd)
{
	/*
	 * This models the meaningful 34970-shaped ordering discovered in the
	 * r44p0 probe: delete the allocation queue while its JIT_ALLOC command is
	 * still blocked on the pending list, before the freeing queue is drained.
	 */
	pr_info("34970-shaped-demo: [4] delete_queue(q_alloc) while pending=%u blocked=%u\n",
		q_alloc->pending, cmd->blocked);
	q_alloc->deleted = 1;
	kfree(q_alloc);

	demo_finish_jit_alloc_after_delete(cmd);
}

static int __init controlled_34970_shaped_cred_init(void)
{
	struct demo_kcpu_queue *q_wait;
	struct demo_kcpu_queue *q_alloc;
	struct demo_kcpu_queue *q_set;
	struct demo_jit_alloc_cmd *cmd;
	struct demo_fake_cred *cred;

	pr_info("34970-shaped-demo: loading lab-only CVE-2023-34970-shaped fake cred demo\n");
	pr_info("34970-shaped-demo: real credentials are not read, written, or installed\n");

	q_wait = kzalloc(sizeof(*q_wait), GFP_KERNEL);
	q_alloc = kzalloc(sizeof(*q_alloc), GFP_KERNEL);
	q_set = kzalloc(sizeof(*q_set), GFP_KERNEL);
	cmd = kzalloc(sizeof(*cmd), GFP_KERNEL);
	cred = kzalloc(sizeof(*cred), GFP_KERNEL);
	if (!q_wait || !q_alloc || !q_set || !cmd || !cred) {
		kfree(q_wait);
		kfree(q_alloc);
		kfree(q_set);
		kfree(cmd);
		kfree(cred);
		return -ENOMEM;
	}

	q_wait->id = 0;
	q_alloc->id = 1;
	q_set->id = 2;
	strscpy(q_wait->name, "q_wait", sizeof(q_wait->name));
	strscpy(q_alloc->name, "q_alloc", sizeof(q_alloc->name));
	strscpy(q_set->name, "q_set", sizeof(q_set->name));

	init_fake_cred(cred);
	print_fake_cred("before", cred);

	pr_info("34970-shaped-demo: [1] q_wait allocates seed JIT ids\n");
	q_wait->pending = 1;
	pr_info("34970-shaped-demo: [2] q_wait blocks on CQS before delayed JIT_FREE\n");
	q_wait->cqs_wait = 1;

	demo_pending_add(q_alloc, cmd, cred);
	demo_delete_alloc_first(q_alloc, cmd);

	print_fake_cred("after", cred);
	pr_info("34970-shaped-demo: real process credentials unchanged; fake cred overwrite is lab-only\n");

	/*
	 * q_alloc was intentionally freed in demo_delete_alloc_first(). The
	 * remaining objects are normal module allocations and can be released.
	 */
	list_del_init(&cmd->pending_node);
	kfree(q_wait);
	kfree(q_set);
	kfree(cmd);
	kfree(cred);

	return 0;
}

static void __exit controlled_34970_shaped_cred_exit(void)
{
	pr_info("34970-shaped-demo: unloaded\n");
}

module_init(controlled_34970_shaped_cred_init);
module_exit(controlled_34970_shaped_cred_exit);

MODULE_LICENSE("GPL");
MODULE_AUTHOR("MaliGPU lab");
MODULE_DESCRIPTION("CVE-2023-34970-shaped controlled UAF fake cred overwrite demo");
