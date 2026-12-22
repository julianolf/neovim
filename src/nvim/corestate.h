#pragma once

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

// Implemented in corestate.zig.

/// Counts of the last Normal mode command (v:count, v:count1, v:prevcount).
typedef struct {
  int64_t count;
  int64_t count1;
  int64_t prevcount;
} CmdCount;

/// Why nvim is exiting (v:exitreason).
typedef enum {
  kExitReasonNone,        ///< Not exiting, or the exit was canceled.
  kExitReasonQuit,        ///< :quit, :qall, :wq, ZZ, ZQ, …
  kExitReasonRestart,     ///< :restart, ZR.
  kExitReasonRestartBang,  ///< :restart!, [count]ZR.
} ExitReason;

CmdCount cmdcount_get(void);
/// Store the count of a new command. With "set_prevcount" the old count becomes prevcount first.
void cmdcount_set(int64_t count, int64_t count1, bool set_prevcount);
void cmdcount_restore(CmdCount saved);

ExitReason exitreason_get(void);
void exitreason_set(ExitReason reason);
const char *exitreason_name(ExitReason reason);

/// String state (the v: variable each one used to be).
typedef enum {
  kCoreStrServername,    ///< v:servername: the primary server address.
  kCoreStrProgpath,      ///< v:progpath: absolute path of the nvim executable.
  kCoreStrOperator,      ///< v:operator: the pending operator.
  kCoreStrTermresponse,  ///< v:termresponse: the last terminal response.
  kCoreStrErrmsg,        ///< v:errmsg: the last error message.
  kCoreStrScrollstart,   ///< v:scrollstart: where the screen first scrolled.
} CoreStr;

/// Never NULL; "" when unset. Valid until the next corestr_set() of the same string.
const char *corestr_get(CoreStr s);
/// Store a copy of "value" ("len" bytes, or up to NUL when negative). NULL clears it.
void corestr_set(CoreStr s, const char *value, ptrdiff_t len);

/// Boolean state.
typedef enum {
  kCoreFlagTesting,    ///< v:testing: running tests, set by test scripts.
  kCoreFlagCascading,  ///< v:cascading: multicursor is replaying an edit on the other cursors.
} CoreFlag;

bool coreflag_get(CoreFlag f);
void coreflag_set(CoreFlag f, bool value);

/// Store a copy of the command line nvim was started with (v:argv).
void startargs_set(char **argv, int argc);
/// Returns the stored arguments, and their count in "argc".
char *const *startargs_get(int *argc);
