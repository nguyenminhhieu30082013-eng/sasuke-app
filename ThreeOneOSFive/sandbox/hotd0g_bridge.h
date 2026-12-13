#ifndef hotd0g_bridge_h
#define hotd0g_bridge_h

#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Runs the hotd0g sandbox escape and opens the container roots 3105 needs.
/// Returns 0 when a foreign app container is readable or writable afterwards.
int hotd0g_escape(void);

/// Grants one path through PhotosFileProvider traversal. Used for extra roots.
/// Returns 0 on success, -1 on failure.
int hotd0g_grant_path(const char *path);

/// Non-zero when the process can read another app's container.
int hotd0g_access_active(void);

/// Non-zero when the process can write inside the shared app-container root.
int hotd0g_write_active(void);

/// Bitmask: 1 = foreign app container readable, 2 = writable. This is the
/// cheap combined probe used by the UI; it keeps a proof path so repeat calls
/// do not walk the whole container directory.
int hotd0g_access_flags(void);

/// Re-arm the access probes for a manual refresh. The read proof is kept but
/// revalidated with one metadata open on the next check; the write probe is
/// dropped and will run again.
void hotd0g_invalidate_access_cache(void);

/// Last human-readable failure, or NULL. The pointer stays valid until the next call.
const char *hotd0g_last_error(void);

/// Supplies a Files/FileProvider bookmark to use as the carrier. A plain local
/// bookmark is completed with a synthetic fp: identifier. Pass NULL/0 to clear
/// it and fall back to the built-in Mobile Documents / own-container carrier.
int hotd0g_set_carrier_bookmark(const void *bytes, size_t length);

/// 0 = no carrier, 1 = real fp: bookmark, 2 = plain bookmark with synthetic id.
int hotd0g_carrier_kind(void);

#ifdef __cplusplus
}
#endif

#endif
