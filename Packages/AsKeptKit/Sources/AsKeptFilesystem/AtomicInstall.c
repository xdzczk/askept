#if defined(__linux__)
#define _GNU_SOURCE
#endif
#include "AsKeptFilesystem.h"
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <sys/file.h>
#include <unistd.h>

int askept_install_directory(const char *staged, const char *destination, int replace) {
#if defined(__APPLE__)
    int result = renameatx_np(AT_FDCWD, staged, AT_FDCWD, destination, replace ? RENAME_SWAP : RENAME_EXCL);
#elif defined(__linux__)
    int result = renameat2(AT_FDCWD, staged, AT_FDCWD, destination, replace ? RENAME_EXCHANGE : RENAME_NOREPLACE);
#else
#error Atomic record installation requires an exclusive and an exchange rename.
#endif
    return result == 0 ? 0 : errno;
}

int askept_lock_library(const char *path, int exclusive) {
    int descriptor = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (descriptor < 0) {
        return -errno;
    }
    int result;
    do {
        result = flock(descriptor, exclusive ? LOCK_EX | LOCK_NB : LOCK_SH);
    } while (result < 0 && errno == EINTR);
    if (result == 0) {
        return descriptor;
    }
    int error = errno;
    close(descriptor);
    return -error;
}

void askept_unlock_library(int descriptor) {
    close(descriptor);
}
