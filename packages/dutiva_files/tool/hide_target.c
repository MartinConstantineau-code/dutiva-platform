/* Validation-only LD_PRELOAD shim for the owner-only publication race.
   It hides one pre-existing target from userspace stat calls so the probe's
   check-then-publish sequence can be tested deterministically. The final
   filesystem publication operation still sees the real target. */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>

static int hidden(const char *path) {
  const char *target = getenv("HIDE_TARGET");
  return target != NULL && path != NULL && strcmp(path, target) == 0;
}

static int hide_result(void) {
  errno = ENOENT;
  return -1;
}

int fstatat(int dirfd, const char *path, struct stat *buf, int flags) {
  static int (*real_fstatat)(int, const char *, struct stat *, int) = NULL;
  if (real_fstatat == NULL) real_fstatat = dlsym(RTLD_NEXT, "fstatat");
  if (hidden(path)) return hide_result();
  return real_fstatat(dirfd, path, buf, flags);
}

int fstatat64(int dirfd, const char *path, struct stat64 *buf, int flags) {
  static int (*real_fstatat64)(int, const char *, struct stat64 *, int) = NULL;
  if (real_fstatat64 == NULL) real_fstatat64 = dlsym(RTLD_NEXT, "fstatat64");
  if (hidden(path)) return hide_result();
  return real_fstatat64(dirfd, path, buf, flags);
}

int __fxstatat(int ver, int dirfd, const char *path, struct stat *buf, int flags) {
  static int (*real_fxstatat)(int, int, const char *, struct stat *, int) = NULL;
  if (real_fxstatat == NULL) real_fxstatat = dlsym(RTLD_NEXT, "__fxstatat");
  if (hidden(path)) return hide_result();
  return real_fxstatat(ver, dirfd, path, buf, flags);
}

int __fxstatat64(int ver, int dirfd, const char *path, struct stat64 *buf, int flags) {
  static int (*real_fxstatat64)(int, int, const char *, struct stat64 *, int) = NULL;
  if (real_fxstatat64 == NULL) real_fxstatat64 = dlsym(RTLD_NEXT, "__fxstatat64");
  if (hidden(path)) return hide_result();
  return real_fxstatat64(ver, dirfd, path, buf, flags);
}

int statx(int dirfd, const char *path, int flags, unsigned int mask, struct statx *buf) {
  static int (*real_statx)(int, const char *, int, unsigned int, struct statx *) = NULL;
  if (real_statx == NULL) real_statx = dlsym(RTLD_NEXT, "statx");
  if (hidden(path)) return hide_result();
  return real_statx(dirfd, path, flags, mask, buf);
}

int lstat(const char *path, struct stat *buf) {
  static int (*real_lstat)(const char *, struct stat *) = NULL;
  if (real_lstat == NULL) real_lstat = dlsym(RTLD_NEXT, "lstat");
  if (hidden(path)) return hide_result();
  return real_lstat(path, buf);
}

int stat(const char *path, struct stat *buf) {
  static int (*real_stat)(const char *, struct stat *) = NULL;
  if (real_stat == NULL) real_stat = dlsym(RTLD_NEXT, "stat");
  if (hidden(path)) return hide_result();
  return real_stat(path, buf);
}
