// SPDX-License-Identifier: GPL-2.0
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

#define KBASE_IOCTL_TYPE 0x80
#define KBASE_IOCTL_VERSION_CHECK _IOWR(KBASE_IOCTL_TYPE, 0, struct kbase_ioctl_version_check)
#define KBASE_IOCTL_SET_FLAGS _IOW(KBASE_IOCTL_TYPE, 1, struct kbase_ioctl_set_flags)
#define KBASE_IOCTL_GET_DDK_VERSION _IOW(KBASE_IOCTL_TYPE, 13, struct kbase_ioctl_get_ddk_version)

struct kbase_ioctl_version_check {
	uint16_t major;
	uint16_t minor;
};

struct kbase_ioctl_set_flags {
	uint32_t create_flags;
};

struct kbase_ioctl_get_ddk_version {
	uint64_t version_buffer;
	uint32_t size;
	uint32_t padding;
};

int main(void)
{
	struct kbase_ioctl_version_check version = {
		.major = 11,
		.minor = 21,
	};
	struct kbase_ioctl_set_flags flags = {
		.create_flags = 0,
	};
	char ddk[128] = { 0 };
	struct kbase_ioctl_get_ddk_version ddk_req = {
		.version_buffer = (uintptr_t)ddk,
		.size = sizeof(ddk),
	};
	int fd;

	fd = open("/dev/mali0", O_RDWR | O_CLOEXEC);
	if (fd < 0) {
		fprintf(stderr, "mali_smoke: open /dev/mali0 failed: %s\n",
			strerror(errno));
		return 1;
	}

	if (ioctl(fd, KBASE_IOCTL_VERSION_CHECK, &version) != 0) {
		fprintf(stderr, "mali_smoke: VERSION_CHECK failed: %s\n",
			strerror(errno));
		close(fd);
		return 2;
	}

	printf("mali_smoke: kernel UAPI version %u.%u\n",
	       version.major, version.minor);

	if (ioctl(fd, KBASE_IOCTL_SET_FLAGS, &flags) != 0) {
		fprintf(stderr, "mali_smoke: SET_FLAGS failed: %s\n",
			strerror(errno));
		close(fd);
		return 3;
	}

	if (ioctl(fd, KBASE_IOCTL_GET_DDK_VERSION, &ddk_req) != 0) {
		fprintf(stderr, "mali_smoke: GET_DDK_VERSION failed: %s\n",
			strerror(errno));
		close(fd);
		return 0;
	}

	printf("mali_smoke: DDK version %s\n", ddk);
	close(fd);
	return 0;
}
