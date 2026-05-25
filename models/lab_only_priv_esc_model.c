#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <stddef.h>
#include <string.h>
#include <unistd.h>

/*
 * Lab-only exploitability model.
 *
 * This program intentionally does not touch real kernel memory, credentials,
 * devices, ioctls, or namespaces. It models the usual post-UAF escalation shape
 * with user-space objects so a presentation can show impact without producing
 * a portable local privilege escalation exploit.
 */

struct lab_gpu_page {
	uint8_t bytes[128];
};

struct lab_gpu_mapping {
	struct lab_gpu_page *page;
};

struct lab_cred {
	uint32_t uid;
	uint32_t gid;
	uint32_t euid;
	uint32_t egid;
	char label[24];
};

static void die_oom(const void *ptr)
{
	if (!ptr) {
		perror("calloc");
		exit(1);
	}
}

static void hexdump_u32_creds(const struct lab_cred *cred, const char *tag)
{
	printf("%s uid=%u gid=%u euid=%u egid=%u label=%s\n",
	       tag,
	       cred->uid,
	       cred->gid,
	       cred->euid,
	       cred->egid,
	       cred->label);
}

static void stale_gpu_write32(struct lab_gpu_mapping *stale, size_t offset, uint32_t value)
{
	if (offset + sizeof(value) > sizeof(stale->page->bytes)) {
		fprintf(stderr, "offset outside modeled GPU page\n");
		exit(2);
	}

	memcpy(stale->page->bytes + offset, &value, sizeof(value));
}

int main(void)
{
	puts("[lab-only] UAF-to-privilege-impact model");
	printf("[lab-only] real process uid=%u euid=%u; this program will not change them\n",
	       (unsigned)getuid(),
	       (unsigned)geteuid());

	struct lab_gpu_mapping stale = {
		.page = calloc(1, sizeof(*stale.page)),
	};
	die_oom(stale.page);
	strcpy((char *)stale.page->bytes, "old GPU backing page");

	puts("[1] vulnerable path frees a GPU backing page while a stale mapping remains");
	free(stale.page);

	puts("[2] allocator reuses that slot for a credential-like kernel object");
	struct lab_cred *cred = calloc(1, sizeof(*cred));
	die_oom(cred);
	cred->uid = 1000;
	cred->gid = 1000;
	cred->euid = 1000;
	cred->egid = 1000;
	strcpy(cred->label, "simulated_cred");
	hexdump_u32_creds(cred, "    before:");

	puts("[3] stale GPU write primitive targets the reused object");
	stale.page = (struct lab_gpu_page *)cred;
	stale_gpu_write32(&stale, offsetof(struct lab_cred, uid), 0);
	stale_gpu_write32(&stale, offsetof(struct lab_cred, gid), 0);
	stale_gpu_write32(&stale, offsetof(struct lab_cred, euid), 0);
	stale_gpu_write32(&stale, offsetof(struct lab_cred, egid), 0);

	hexdump_u32_creds(cred, "    after: ");

	if (cred->uid == 0 && cred->gid == 0 && cred->euid == 0 && cred->egid == 0) {
		puts("[+] simulated privilege impact reached: fake cred is now uid 0");
	} else {
		puts("[-] simulated privilege impact failed");
		free(cred);
		return 1;
	}

	printf("[lab-only] real process uid=%u euid=%u remains unchanged\n",
	       (unsigned)getuid(),
	       (unsigned)geteuid());
	puts("[lab-only] no root shell is spawned; use this only as presentation evidence");

	free(cred);
	return 0;
}
