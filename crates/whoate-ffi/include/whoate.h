/* whoate C ABI. Every returned string is UTF-8 JSON owned by the library and
 * must be released with whoate_string_free. Errors are JSON, not NULL:
 *   {"schema":"whoate/v1","error":{"code":N,"message":"..."}}
 *   code 1 = internal or sampling failure, 2 = invalid argument, 3 = not found.
 * One engine must be used from one thread at a time. */
#ifndef WHOATE_H
#define WHOATE_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct WhoateEngine WhoateEngine;

/* NULL when the native sampler, configuration or knowledge base fails. */
WhoateEngine *whoate_engine_new(void);

/* whoate/v1 report. Each owner's history holds at most 60 evenly spaced
 * points ending at the newest one. host.cpu is whole-machine CPU since the
 * previous sample. */
char *whoate_engine_tick(WhoateEngine *engine);

/* Independent host projection: {"schema":"whoate/host-v1","taken_at", "host"}.
 * No engine, process enumeration, session reads or worker creation.
 * host.cpu {status, usage_pct, system_pct, load_1m, logical_cores, reason}
 * differs from the previous call; optional system_pct is described below.
 * The first call is status "missing".
 * Optional host.swap_in_bytes_per_s / swap_out_bytes_per_s are VM page
 * differences in bytes per second, absent on the first read, counter regression,
 * zero page size or non-positive interval.
 * Optional host.cpu.system_pct shares usage_pct's total-tick denominator
 * and is present only when usage_pct is available. It includes all processes'
 * kernel-mode time, not only kernel_task. These reads stay lightweight. */
char *whoate_host_json(void);

/* active=0 cancels/joins owned workers; 1 permits restart. Retains report/history.
 * Returns {"schema":"whoate/control-v1","active":bool}, or the standard error.
 * Uses the same exclusive-engine threading rule as tick. */
char *whoate_engine_set_active(WhoateEngine *engine, int32_t active);

/* Phase 11: diagnosis text language from the next tick on; language 1 = zh,
 * 2 = en. Keeps report/history/caches. Returns {"schema":"whoate/control-v1",
 * "language":"zh"|"en"}, or the standard error with code 2 for any other value
 * or a NULL engine. A debug engine replaying a report file accepts the call but
 * its text stays as recorded. Same exclusive-engine threading rule as tick. */
char *whoate_engine_set_language(WhoateEngine *engine, int32_t language);

/* Report holding only the owner(s) containing pid, with full history, plus
 * "procs": those owners' processes (argv redacted) and their ancestors up to
 * launchd; empty when replaying a report. Ticks once first if needed. */
char *whoate_why(WhoateEngine *engine, int32_t pid);

/* Returns 0, 3 (a pid is missing), 4 (a pid was refused; wins over 3) or
 * 2 (pids NULL or n <= 0). force = 0 sends SIGTERM to identities from the
 * latest live tick and waits 5 seconds; force = 1 sends SIGKILL only to pids
 * still alive after that request, reusing its identities. When err is not
 * NULL, *err receives {"schema","executed","results":[{pid,status,reason}],
 * "missing_targets","memory"} with status terminated / still_alive /
 * refused / missing; free it with whoate_string_free. */
int32_t whoate_kill(const int32_t *pids, int32_t n, int32_t force, char **err);

/* {"schema":"whoate/v1","insights":[...]}, same entries as
 * `whoate insights --list`. */
char *whoate_insights_json(void);

/* NULL is a no-op for both. */
void whoate_string_free(char *s);
void whoate_engine_free(WhoateEngine *engine);

#ifdef WHOATE_DEBUG
/* Debug builds only. A file with "owners" replays as a report; otherwise it
 * is a Snapshot run through the full pipeline. NULL on any failure. */
WhoateEngine *whoate_engine_new_from_fixture(const char *path);
#endif

#ifdef __cplusplus
}
#endif

#endif
