/* FinaSU adaptation of DrRootZygisk: shared built-in engine/runtime paths.
 * Upstream copyright and license notices remain in LICENSE/NOTICE.
 */
#ifndef DRROOTZYGISK_PATHS_H
#define DRROOTZYGISK_PATHS_H

#define DRROOTZYGISK_ENGINE_DIR "/data/adb/ksu/bin/drroot_zygisk"
#define DRROOTZYGISK_RUNTIME_DIR "/data/adb/ksu/.zygisk"
#define DRROOTZYGISK_STATE_FILE DRROOTZYGISK_RUNTIME_DIR "/state.json"
#define DRROOTZYGISK_MONITOR_LOCK DRROOTZYGISK_RUNTIME_DIR "/monitor.lock"
#define DRROOTZYGISK_DAEMON_BASE DRROOTZYGISK_ENGINE_DIR "/bin/zygiskd"
#define DRROOTZYGISK_TRACER_BASE DRROOTZYGISK_ENGINE_DIR "/bin/zygisk-ptrace"

#endif
