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
  kCoreStrWarningmsg,    ///< v:warningmsg: the last warning message.
  kCoreStrStatusmsg,     ///< v:statusmsg: the last status message.
  kCoreStrThisSession,   ///< v:this_session: the file of the last :mksession.
  kCoreStrProgname,      ///< v:progname: the name nvim was started with.
  kCoreStrLang,          ///< v:lang: the locale for messages.
  kCoreStrLcTime,        ///< v:lc_time: the locale for time messages.
  kCoreStrCtype,         ///< v:ctype: the locale for character types.
  kCoreStrCollate,       ///< v:collate: the locale for collation order.
  kCoreStrSwapcommand,   ///< v:swapcommand: the Normal mode command to run after the file opens.
  kCoreStrFolddashes,  ///< v:folddashes: dashes of the closed fold, for 'foldtext'.
  kCoreStrFname,  ///< v:fname: the file name for 'includeexpr'.
  kCoreStrFnameIn,  ///< v:fname_in: the input file for 'charconvert', 'patchexpr' and 'diffexpr'.
  kCoreStrFnameOut,  ///< v:fname_out: the output file for 'charconvert', 'patchexpr' and 'diffexpr'.
  kCoreStrFnameNew,  ///< v:fname_new: the new file for 'diffexpr'.
  kCoreStrFnameDiff,  ///< v:fname_diff: the patch file for 'patchexpr'.
  kCoreStrCharconvertFrom,  ///< v:charconvert_from: the encoding to convert from, for 'charconvert'.
  kCoreStrCharconvertTo,    ///< v:charconvert_to: the encoding to convert to, for 'charconvert'.
  kCoreStrRegister,         ///< v:register: the register named for the current Normal mode command.
  kCoreStrStartreason,      ///< v:startreason: why nvim started ("normal", "restart", ...).
  kCoreStrChar,             ///< v:char: the typed character, for <expr> maps, 'formatexpr', events.
} CoreStr;

/// Never NULL; "" when unset. Valid until the next corestr_set() of the same string.
const char *corestr_get(CoreStr s);
/// Store a copy of "value" ("len" bytes, or up to NUL when negative). NULL clears it.
void corestr_set(CoreStr s, const char *value, ptrdiff_t len);
/// Set v:register to register "regname"; 0 and ' ' mean the unnamed register.
void corestr_set_register(int regname);
/// Set v:char to character "c".
void corestr_set_char(int c);

/// Boolean state.
typedef enum {
  kCoreFlagTesting,    ///< v:testing: running tests, set by test scripts.
  kCoreFlagCascading,    ///< v:cascading: multicursor is replaying an edit on the other cursors.
  kCoreFlagVimDidInit,   ///< v:vim_did_init: startup scripts have run, plugins are next.
  kCoreFlagVimDidEnter,  ///< v:vim_did_enter: startup is done, just before VimEnter.
  kCoreFlagProfiling,    ///< v:profiling: ":profile start" was used.
} CoreFlag;

bool coreflag_get(CoreFlag f);
void coreflag_set(CoreFlag f, bool value);

/// Number state.
typedef enum {
  kCoreNumShellError,  ///< v:shell_error: exit status of the last shell command.
  kCoreNumStarttime,   ///< v:starttime: when nvim started, in ns.
  kCoreNumUseractive,  ///< v:useractive: when the user last typed, in ns.
  kCoreNumLnum,  ///< v:lnum: the line number for an option expression.
  kCoreNumVirtnum,  ///< v:virtnum: the virtual line number for 'statuscolumn'.
  kCoreNumRelnum,  ///< v:relnum: the relative line number for 'statuscolumn'.
  kCoreNumFoldstart,  ///< v:foldstart: first line of the closed fold, for 'foldtext'.
  kCoreNumFoldend,  ///< v:foldend: last line of the closed fold, for 'foldtext'.
  kCoreNumFoldlevel,  ///< v:foldlevel: level of the closed fold, for 'foldtext'.
  kCoreNumMouseWin,  ///< v:mouse_win: window number of the last mouse click from getchar().
  kCoreNumMouseWinid,  ///< v:mouse_winid: window ID of the last mouse click from getchar().
  kCoreNumMouseLnum,  ///< v:mouse_lnum: line number of the last mouse click from getchar().
  kCoreNumMouseCol,  ///< v:mouse_col: column of the last mouse click from getchar().
} CoreNum;

int64_t corenum_get(CoreNum n);
void corenum_set(CoreNum n, int64_t value);

/// String lists.
typedef enum {
  kCoreArgsStart,     ///< v:argv: the command line nvim was started with.
  kCoreArgsFiles,     ///< v:argf: the full paths of the file arguments.
  kCoreArgsOldfiles,  ///< v:oldfiles: the files with marks in the ShaDa file, most recent first.
} CoreArgs;

/// Store a copy of "argc" strings ("argv" may be NULL when "argc" is 0).
void coreargs_set(CoreArgs l, char **argv, int argc);
/// Returns the stored arguments, and their count in "argc".
char *const *coreargs_get(CoreArgs l, int *argc);

/// What a v: variable name refers to in corestate.
typedef enum {
  kCoreVarStr,         ///< A CoreStr, "index" says which.
  kCoreVarFlag,        ///< A CoreFlag.
  kCoreVarNum,         ///< A CoreNum.
  kCoreVarArgs,        ///< A CoreArgs.
  kCoreVarCount,       ///< v:count
  kCoreVarCount1,      ///< v:count1
  kCoreVarPrevcount,   ///< v:prevcount
  kCoreVarExitreason,  ///< v:exitreason
} CoreVarKind;

typedef struct {
  CoreVarKind kind;
  int index;
} CoreVar;

/// Find the state behind v:{name} ("len" bytes). False if it isn't kept in corestate.
bool corestate_lookup(const char *name, size_t len, CoreVar *out);
