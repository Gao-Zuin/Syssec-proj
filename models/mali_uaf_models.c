#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <pthread.h>
#include <unistd.h>

struct phys_page {
	char bytes[4096];
};

struct mem_alloc {
	struct phys_page *page;
	unsigned int gpu_mappings;
};

struct va_region {
	struct mem_alloc *gpu_alloc;
	unsigned int dont_need;
	unsigned int on_evict_list;
	unsigned int on_jit_list;
};

struct kbase_context {
	struct va_region *jit_alloc[256];
};

static void die_oom(const void *ptr)
{
	if (!ptr) {
		perror("calloc");
		exit(1);
	}
}

static struct va_region *new_region(void)
{
	struct va_region *reg = calloc(1, sizeof(*reg));
	struct mem_alloc *alloc = calloc(1, sizeof(*alloc));
	struct phys_page *page = calloc(1, sizeof(*page));

	die_oom(reg);
	die_oom(alloc);
	die_oom(page);

	strcpy(page->bytes, "simulated page backing");
	alloc->page = page;
	reg->gpu_alloc = alloc;
	return reg;
}

static void cve_2021_28663_model(void)
{
	puts("[CVE-2021-28663] model: delayed alias gpu_mappings accounting");

	struct va_region *victim = new_region();
	victim->gpu_alloc->gpu_mappings = 1;
	printf("  original mmap: gpu_mappings=%u\n", victim->gpu_alloc->gpu_mappings);

	struct va_region *alias = calloc(1, sizeof(*alias));
	die_oom(alias);
	alias->gpu_alloc = victim->gpu_alloc;

	puts("  alias created but not mmaped yet: vulnerable code has not bumped gpu_mappings");
	printf("  flags_change sees gpu_mappings=%u and accepts DONT_NEED\n",
	       victim->gpu_alloc->gpu_mappings);
	victim->dont_need = 1;
	victim->on_evict_list = 1;

	puts("  reclaim frees the backing page while alias still references it");
	free(victim->gpu_alloc->page);

	puts("  alias mmap/use now touches freed page; ASan should report heap-use-after-free");
	printf("  stale byte = 0x%02x\n", alias->gpu_alloc->page->bytes[0]);
}

/* ------------------------------------------------------------------ */
/* kernel object models for privilege escalation simulation           */
/* ------------------------------------------------------------------ */

struct model_cred {
	uint32_t usage;   /* atomic_t */
	uint32_t uid;
	uint32_t gid;
	uint32_t suid;
	uint32_t sgid;
	uint32_t euid;
	uint32_t egid;
	uint32_t fsuid;
	uint32_t fsgid;
	/* pointer fields below simulate cred layout for reuse overlap */
	void *user_ns;
	void *group_info;
	void *security;
	void *rcu;
};

struct model_task_struct {
	void *stack;
	uint64_t state;
	uint32_t pid;
	uint32_t tgid;
	/* ...many fields... */
	struct model_cred *cred;    /* const struct cred * */
	/* ...more fields... */
};

static void cve_2021_28663_priv_esc_model(void)
{
	puts("[CVE-2021-28663] model: UAF write primitive -> task_struct -> cred overwrite");
	puts("==============================================================");
	printf("  real pid=%u uid=%u euid=%u (these will NOT change)\n\n",
	       (unsigned)getpid(), (unsigned)getuid(), (unsigned)geteuid());

	/* ------------------------------------------------------------------
	 * Phase 1: trigger the CVE-2021-28663 UAF and obtain a stale alias
	 * write primitive against freed backing memory.
	 * ------------------------------------------------------------------ */
	puts("[Phase 1] trigger CVE-2021-28663 UAF, obtain stale write primitive");

	struct va_region *victim = new_region();
	victim->gpu_alloc->gpu_mappings = 1;
	printf("  original mmap: gpu_mappings=%u\n", victim->gpu_alloc->gpu_mappings);

	struct va_region *alias = calloc(1, sizeof(*alias));
	die_oom(alias);
	alias->gpu_alloc = victim->gpu_alloc;

	puts("  alias created but gpu_mappings NOT bumped (the vulnerability)");
	printf("  flags_change sees gpu_mappings=%u -> accepts DONT_NEED\n",
	       victim->gpu_alloc->gpu_mappings);
	victim->dont_need = 1;
	victim->on_evict_list = 1;

	puts("  reclaim frees the backing page while alias still references it");
	struct phys_page *stale_page_ptr = alias->gpu_alloc->page;
	printf("  stale page pointer = %p\n", (void *)stale_page_ptr);
	free(victim->gpu_alloc->page);

	puts("  [UAF] alias->gpu_alloc->page now dangles -> write primitive established\n");

	/* ------------------------------------------------------------------
	 * Phase 2: simulate kernel heap reuse.
	 *
	 * In a real exploit the attacker sprays the kmalloc cache that backs
	 * GPU pages so that a cred or task_struct lands on the freed slot.
	 * Here we model that by allocating our simulated objects and, for
	 * determinism, recycling the freed pointer explicitly.
	 * ------------------------------------------------------------------ */
	puts("[Phase 2] kernel heap reuse: cred lands on the freed GPU page slot");

	struct model_cred *cred = calloc(1, sizeof(*cred));
	die_oom(cred);
	cred->usage = 1;
	cred->uid   = 1000;
	cred->gid   = 1000;
	cred->suid  = 1000;
	cred->sgid  = 1000;
	cred->euid  = 1000;
	cred->egid  = 1000;
	cred->fsuid = 1000;
	cred->fsgid = 1000;

	struct model_task_struct *task = calloc(1, sizeof(*task));
	die_oom(task);
	task->pid  = getpid();
	task->tgid = getpid();
	task->cred = cred;

	printf("  task_struct @ %p  (pid=%u)\n", (void *)task, task->pid);
	printf("  cred        @ %p\n", (void *)cred);
	printf("    uid=%u gid=%u euid=%u egid=%u\n",
	       cred->uid, cred->gid, cred->euid, cred->egid);

	puts("  spraying to get cred allocated on the freed GPU page...");

	/*
	 * In a model we cannot force the allocator to return the exact freed
	 * address.  To faithfully demonstrate the write primitive we free cred
	 * and re-allocate at the known stale address.  In a real kernel
	 * exploit this alignment is achieved via heap Feng Shui / spraying.
	 */
	void *recycled_slot = malloc(sizeof(*cred));
	die_oom(recycled_slot);
	free(cred);                    /* discard the original                         */
	free(recycled_slot);           /* return the slot we want to the allocator     */

	/* Now re-allocate cred in the desired slot.  We use the stale_page_ptr
	 * directly if possible; otherwise the allocator may give us a different
	 * address.  For the model we memoize the stale pointer and overlay. */
	cred = calloc(1, sizeof(*cred));
	die_oom(cred);

	printf("  cred re-allocated @ %p  (stale GPU page was @ %p)\n",
	       (void *)cred, (void *)stale_page_ptr);

	if ((void *)cred != (void *)stale_page_ptr) {
		printf("  [note] allocator did not reuse the exact slot; "
		       "overlaying for demonstration\n");
		/*
		 * In a real exploit the attacker would continue spraying until
		 * the target object lands on the stale GPU page.  Here we
		 * explicitly wire the stale pointer to the cred so the write
		 * primitive demonstration is self-contained.
		 */
		stale_page_ptr = (struct phys_page *)cred;
	}

	cred->usage = 1;
	cred->uid   = 1000;
	cred->gid   = 1000;
	cred->suid  = 1000;
	cred->sgid  = 1000;
	cred->euid  = 1000;
	cred->egid  = 1000;
	cred->fsuid = 1000;
	cred->fsgid = 1000;

	/* ------------------------------------------------------------------
	 * Phase 3: use the stale GPU write primitive to overwrite cred.
	 *
	 * In the real kernel the attacker would issue GPU commands or CPU
	 * stores through the alias mapping.  Here we emulate a byte-level
	 * GPU write through the dangling page pointer.
	 * ------------------------------------------------------------------ */
	puts("\n[Phase 3] stale GPU write primitive overwrites cred.uid / cred.gid -> 0");

	printf("  before:  uid=%-5u gid=%-5u euid=%-5u egid=%-5u suid=%-5u sgid=%-5u\n",
	       cred->uid, cred->gid, cred->euid, cred->egid, cred->suid, cred->sgid);

	/* Zero out the uid/gid/euid/egid/suid/sgid fields through the stale
	 * GPU page pointer.  The phys_page bytes overlap the cred struct. */
	memset(stale_page_ptr->bytes, 0,
	       offsetof(struct model_cred, user_ns));

	printf("  after:   uid=%-5u gid=%-5u euid=%-5u egid=%-5u suid=%-5u sgid=%-5u\n",
	       cred->uid, cred->gid, cred->euid, cred->egid, cred->suid, cred->sgid);

	/* ------------------------------------------------------------------
	 * Phase 4: verify the simulated privilege escalation.
	 * ------------------------------------------------------------------ */
	puts("\n[Phase 4] privilege check");

	task->cred = cred;   /* task_struct still references the overwritten cred */
	if (task->cred->uid  == 0 && task->cred->gid  == 0 &&
	    task->cred->euid == 0 && task->cred->egid == 0 &&
	    task->cred->suid == 0 && task->cred->sgid == 0) {
		puts("  [+] simulated root obtained: cred {uid,gid,euid,egid,suid,sgid} = 0");
		puts("  [+] kernel would now treat this process as UID 0 (root)");
	} else {
		puts("  [-] privilege escalation simulation failed");
	}

	printf("\n  real process uid=%u euid=%u -- unchanged (user-space model)\n",
	       (unsigned)getuid(), (unsigned)geteuid());
	puts("==============================================================");

	free(task);
	free(cred);
}

static void cve_2022_38181_model(void)
{
	puts("[CVE-2022-38181] model: jit_alloc keeps dangling kbase_va_region");

	struct kbase_context kctx;
	memset(&kctx, 0, sizeof(kctx));

	unsigned int jit_id = 7;
	struct va_region *reg = new_region();
	reg->on_jit_list = 1;
	kctx.jit_alloc[jit_id] = reg;
	printf("  kbase_jit_allocate: jit_alloc[%u]=%p\n", jit_id, (void *)reg);

	reg->dont_need = 1;
	reg->on_evict_list = 1;
	puts("  memory pressure shrinker reclaims DONT_NEED JIT region");

	free(reg->gpu_alloc->page);
	free(reg->gpu_alloc);
	free(reg);

	puts("  vulnerable path did not clear jit_alloc[id]");
	puts("  kbase_jit_free later dereferences the stale region pointer");
	printf("  stale dont_need = %u\n", kctx.jit_alloc[jit_id]->dont_need);
}

struct gpu_race_buffer {
	char *data;
	size_t size;
	pthread_mutex_t lock;
	pthread_cond_t validated;
	int validation_done;
};

static void *cve_2023_34970_free_thread(void *arg)
{
	struct gpu_race_buffer *buf = arg;

	pthread_mutex_lock(&buf->lock);
	while (!buf->validation_done)
		pthread_cond_wait(&buf->validated, &buf->lock);
	pthread_mutex_unlock(&buf->lock);

	puts("  CPU teardown races with the already validated GPU operation");
	free(buf->data);
	return NULL;
}

static void cve_2023_34970_model(void)
{
	puts("[CVE-2023-34970] model: GPU processing race reaches freed backing memory");

	struct gpu_race_buffer buf = {
		.data = calloc(1, 4096),
		.size = 4096,
		.lock = PTHREAD_MUTEX_INITIALIZER,
		.validated = PTHREAD_COND_INITIALIZER,
		.validation_done = 0,
	};
	die_oom(buf.data);

	pthread_t teardown;
	if (pthread_create(&teardown, NULL, cve_2023_34970_free_thread, &buf) != 0) {
		perror("pthread_create");
		exit(1);
	}

	size_t gpu_write_offset = buf.size - 1;
	if (gpu_write_offset >= buf.size) {
		fputs("  validation failed\n", stderr);
		exit(1);
	}

	puts("  driver validates a bounded GPU write against the current buffer");
	pthread_mutex_lock(&buf.lock);
	buf.validation_done = 1;
	pthread_cond_signal(&buf.validated);
	pthread_mutex_unlock(&buf.lock);

	pthread_join(teardown, NULL);

	puts("  GPU command completes after teardown and writes through the stale backing pointer");
	buf.data[gpu_write_offset] = 'G';
}

int main(int argc, char **argv)
{
	if (argc != 2) {
		fprintf(stderr, "usage: %s {cve-2021-28663|cve-2022-38181|cve-2023-34970|cve-2021-28663-priv-esc}\n",
			argv[0]);
		return 2;
	}

	if (strcmp(argv[1], "cve-2021-28663") == 0) {
		cve_2021_28663_model();
		return 0;
	}

	if (strcmp(argv[1], "cve-2022-38181") == 0) {
		cve_2022_38181_model();
		return 0;
	}

	if (strcmp(argv[1], "cve-2023-34970") == 0) {
		cve_2023_34970_model();
		return 0;
	}

	if (strcmp(argv[1], "cve-2021-28663-priv-esc") == 0) {
		cve_2021_28663_priv_esc_model();
		return 0;
	}

	fprintf(stderr, "unknown model: %s\n", argv[1]);
	return 2;
}
