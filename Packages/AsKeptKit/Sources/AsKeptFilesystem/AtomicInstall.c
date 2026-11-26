#if defined(__linux__)
#define _GNU_SOURCE
#endif
#include "AsKeptFilesystem.h"
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>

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
