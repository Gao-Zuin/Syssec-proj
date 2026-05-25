#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <unistd.h>

#define CONTROLLED_GUP_IOC_MAGIC 'g'
#define CONTROLLED_GUP_IOC_TEST _IOWR(CONTROLLED_GUP_IOC_MAGIC, 1, struct controlled_gup_request)

struct controlled_gup_request {
	uint64_t user_addr;
	uint64_t length;
	int64_t pin_read_ret;
	int64_t pin_write_ret;
};

static void die_errno(const char *what)
{
	fprintf(stderr, "[controlled-gup] %s failed: %s\n", what, strerror(errno));
	exit(1);
}

static void run_case(int fd, const char *name, void *addr, size_t len,
		     int expect_write_success)
{
	struct controlled_gup_request req = {
		.user_addr = (uintptr_t)addr,
		.length = len,
	};

	if (ioctl(fd, CONTROLLED_GUP_IOC_TEST, &req) != 0)
		die_errno("ioctl CONTROLLED_GUP_IOC_TEST");

	printf("[controlled-gup] %s addr=%p read_pin=%lld write_pin=%lld\n",
	       name, addr, (long long)req.pin_read_ret,
	       (long long)req.pin_write_ret);

	if (req.pin_read_ret != 1) {
		fprintf(stderr, "[controlled-gup] FAIL: %s read pin should succeed\n", name);
		exit(2);
	}

	if (expect_write_success && req.pin_write_ret != 1) {
		fprintf(stderr, "[controlled-gup] FAIL: %s write pin should succeed\n", name);
		exit(2);
	}

	if (!expect_write_success && req.pin_write_ret >= 0) {
		fprintf(stderr, "[controlled-gup] FAIL: %s write pin should fail\n", name);
		exit(2);
	}
}

int main(void)
{
	const size_t page = (size_t)sysconf(_SC_PAGESIZE);
	int fd;
	void *rw_page;
	void *ro_page;

	fd = open("/dev/controlled_gup_ro", O_RDWR | O_CLOEXEC);
	if (fd < 0)
		die_errno("open /dev/controlled_gup_ro");

	rw_page = mmap(NULL, page, PROT_READ | PROT_WRITE,
		       MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
	if (rw_page == MAP_FAILED)
		die_errno("mmap rw_page");
	memset(rw_page, 0x41, page);

	ro_page = mmap(NULL, page, PROT_READ | PROT_WRITE,
		       MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
	if (ro_page == MAP_FAILED)
		die_errno("mmap ro_page");
	memset(ro_page, 0x42, page);
	if (mprotect(ro_page, page, PROT_READ) != 0)
		die_errno("mprotect ro_page");

	printf("[controlled-gup] verifying generic GUP permission behavior\n");
	run_case(fd, "rw_page", rw_page, page, 1);
	run_case(fd, "ro_page", ro_page, page, 0);
	printf("[controlled-gup] PASS: FOLL_WRITE rejects read-only user pages\n");

	return 0;
}
