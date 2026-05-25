#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

struct fake_va_region {
	uint64_t field0;
	uint64_t field1;
	uint64_t field2;
};

struct victim_reuse {
	char secret[sizeof(struct fake_va_region)];
};

static void *single_slot;

static void *slot_alloc(size_t size)
{
	if (size > sizeof(struct fake_va_region)) {
		fprintf(stderr, "slot too small\n");
		exit(1);
	}

	if (!single_slot) {
		single_slot = calloc(1, sizeof(struct fake_va_region));
		if (!single_slot) {
			perror("calloc");
			exit(1);
		}
	}

	return single_slot;
}

static void slot_free(void *ptr)
{
	if (ptr != single_slot) {
		fprintf(stderr, "invalid free\n");
		exit(1);
	}
}

int main(void)
{
	struct fake_va_region *jit_alloc_id_7;
	struct fake_va_region *reg;
	struct victim_reuse *victim;

	puts("[CVE-2022-38181 controlled leak demo]");

	reg = slot_alloc(sizeof(*reg));
	reg->field0 = 0x1111111111111111ULL;
	reg->field1 = 0x2222222222222222ULL;
	reg->field2 = 0x3333333333333333ULL;
	jit_alloc_id_7 = reg;

	printf("  JIT region allocated at %p and stored in jit_alloc[7]\n", (void *)reg);

	slot_free(reg);
	puts("  region freed, but jit_alloc[7] still keeps the stale pointer");

	victim = slot_alloc(sizeof(*victim));
	memcpy(victim->secret, "FAKE_KERNEL_SECRET_DEMO", sizeof("FAKE_KERNEL_SECRET_DEMO"));
	printf("  a victim object reuses the same slot at %p\n", (void *)victim);

	puts("  stale jit_alloc[7] reads bytes from the reused object:");
	printf("  leaked bytes: %.23s\n", (char *)jit_alloc_id_7);

	return 0;
}
