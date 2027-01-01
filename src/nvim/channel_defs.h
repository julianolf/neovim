#pragma once
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>

#include "nvim/event/defs.h"

#define CHAN_STDIO 1
#define CHAN_STDERR 2

typedef enum {
  kChannelStreamProc,
  kChannelStreamSocket,
  kChannelStreamStdio,
  kChannelStreamStderr,
  kChannelStreamInternal,
} ChannelStreamType;

typedef enum {
  kChannelPartStdin,
  kChannelPartStdout,
  kChannelPartStderr,
  kChannelPartRpc,
  kChannelPartAll,
} ChannelPart;

typedef enum {
  kChannelStdinPipe,
  kChannelStdinNull,
} ChannelStdinMode;

typedef struct {
  RStream in;
  Stream out;
} StdioPair;

typedef struct {
  bool closed;
} StderrState;

typedef struct {
  LuaRef cb;
  bool closed;
} InternalState;

typedef struct {
  Callback cb;
  dict_T *self;
  garray_T buffer;
  bool eof;
  bool buffered;
  bool fwd_err;
  const char *type;
} CallbackReader;

#define CALLBACK_READER_INIT ((CallbackReader){ .cb = CALLBACK_NONE, \
                                                .self = NULL, \
                                                .buffer = GA_EMPTY_INIT_VALUE, \
                                                .buffered = false, \
                                                .fwd_err = false, \
                                                .type = NULL })

/// Options of job_start().
typedef struct {
  CallbackReader on_stdout;
  CallbackReader on_stderr;
  Callback on_exit;
  const char *cwd;        ///< Working directory, NULL for the current one.
  dict_T *env;            ///< Environment variables to add, or NULL.
  const char *term_name;  ///< $TERM for a pty, NULL for the default.
  uint16_t width;         ///< Pty width, 0 for the default.
  uint16_t height;        ///< Pty height, 0 for the default.
  ChannelStdinMode stdin_mode;
  bool clear_env;
  bool detach;
  bool pty;
  bool rpc;
  bool term;              ///< Run in a terminal in the current buffer.
} JobStartOpts;

#define JOB_START_OPTS_INIT ((JobStartOpts){ .on_stdout = CALLBACK_READER_INIT, \
                                             .on_stderr = CALLBACK_READER_INIT, \
                                             .on_exit = CALLBACK_NONE, \
                                             .stdin_mode = kChannelStdinPipe })
