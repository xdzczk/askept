// Returns zero on success or the OS error number. Both paths must be on the same volume.
int askept_install_directory(const char *staged, const char *destination, int replace);

// Returns a descriptor holding a shared or non-blocking exclusive flock, or negative errno.
int askept_lock_library(const char *path, int exclusive);
void askept_unlock_library(int descriptor);
