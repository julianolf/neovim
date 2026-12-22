#pragma once

#include <stdbool.h>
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
