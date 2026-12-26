#ifndef DAEMON_H
#define DAEMON_H

#include <stdbool.h>

#include <unistd.h>

enum drroot_zygiskd_actions {
  ZygoteInjected,
  GetProcessFlags,
  GetInfo,
  ReadModules,
  RequestCompanionSocket,
  GetModuleDir,
  ZygoteRestart,
  UpdateMountNamespace,
  RemoveModule
};

struct zygisk_modules {
  char **modules;
  size_t modules_count;
};

enum root_impl {
  ROOT_IMPL_NONE,
  ROOT_IMPL_APATCH,
  ROOT_IMPL_KERNELSU,
  ROOT_IMPL_MAGISK
};

struct drroot_zygisk_info {
  struct zygisk_modules modules;
  enum root_impl root_impl;
  pid_t pid;
  bool running;
};

enum mount_namespace_state {
  Clean,
  Mounted
};

#include "drroot_zygisk_paths.h"
#define TMP_PATH DRROOTZYGISK_RUNTIME_DIR

static inline const char *drroot_zygiskd_get_path() {
  return TMP_PATH;
}

bool drroot_zygiskd_zygote_injected();

uint32_t drroot_zygiskd_get_process_flags(uid_t uid, const char *const process);

void drroot_zygiskd_get_info(struct drroot_zygisk_info *info);

void free_drroot_zygisk_info(struct drroot_zygisk_info *info);

bool drroot_zygiskd_read_modules(struct zygisk_modules *modules);

void free_modules(struct zygisk_modules *modules);

int drroot_zygiskd_connect_companion(size_t index);

int drroot_zygiskd_get_module_dir(size_t index);

void drroot_zygiskd_zygote_restart();

bool drroot_zygiskd_update_mns(enum mount_namespace_state nms_state, char *buf, size_t buf_size);

bool drroot_zygiskd_remove_module(size_t index);

#endif /* DAEMON_H */
