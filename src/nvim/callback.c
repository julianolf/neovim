// callback.c: the Callback type (Lua functions, and Vimscript functions until the interpreter goes)

#include <assert.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdio.h>

#include "nvim/api/private/defs.h"
#include "nvim/api/private/helpers.h"
#include "nvim/callback.h"
#include "nvim/errors.h"
#include "nvim/eval.h"
#include "nvim/eval/typval_defs.h"
#include "nvim/eval/userfunc.h"
#include "nvim/gettext_defs.h"
#include "nvim/globals.h"
#include "nvim/lua/executor.h"
#include "nvim/memory.h"
#include "nvim/message.h"
#include "nvim/option_vars.h"

#include "callback.c.generated.h"

/// How deep callbacks are nested, to stop runaway recursion at 'maxfuncdepth'.
static int callback_depth = 0;

/// How deep callbacks are nested.
int get_callback_depth(void)
{
  return callback_depth;
}

/// Enter a callback: false (and an error message) if that nests too deep. Pair with
/// callback_leave().
bool callback_enter(void)
{
  if (callback_depth > p_mfd) {
    emsg(_(e_command_too_recursive));
    return false;
  }
  callback_depth++;
  return true;
}

/// Leave a callback entered with callback_enter().
void callback_leave(void)
{
  callback_depth--;
}

/// Unref/free callback
void callback_free(Callback *callback)
  FUNC_ATTR_NONNULL_ALL
{
  switch (callback->type) {
  case kCallbackFuncref:
    func_unref(callback->data.funcref);
    xfree(callback->data.funcref);
    break;
  case kCallbackPartial:
    partial_unref(callback->data.partial);
    break;
  case kCallbackLua:
    NLUA_CLEAR_REF(callback->data.luaref);
    break;
  case kCallbackExpr:
    xfree(callback->data.expr);
    break;
  case kCallbackNone:
    break;
  }
  callback->type = kCallbackNone;
  callback->data.funcref = NULL;
}

/// Copy callback from "src" to "dest", incrementing the refcounts.
void callback_copy(Callback *dest, Callback *src)
  FUNC_ATTR_NONNULL_ALL
{
  dest->type = src->type;
  switch (src->type) {
  case kCallbackPartial:
    dest->data.partial = src->data.partial;
    dest->data.partial->pt_refcount++;
    break;
  case kCallbackFuncref:
    dest->data.funcref = xstrdup(src->data.funcref);
    func_ref(src->data.funcref);
    break;
  case kCallbackLua:
    dest->data.luaref = api_new_luaref(src->data.luaref);
    break;
  case kCallbackExpr:
    dest->data.expr = xstrdup(src->data.expr);
    break;
  default:
    dest->data.funcref = NULL;
    break;
  }
}

/// Generate a string description of a callback
char *callback_to_string(Callback *cb, Arena *arena)
{
  if (cb->type == kCallbackLua) {
    return nlua_funcref_str(cb->data.luaref, arena, true);
  }

  const size_t msglen = 100;
  char *msg = xmallocz(msglen);

  switch (cb->type) {
  case kCallbackFuncref:
    snprintf(msg, msglen, "<vim function: %s>", cb->data.funcref);
    break;
  case kCallbackPartial:
    snprintf(msg, msglen, "<vim partial: %s>", cb->data.partial->pt_name);
    break;
  default:
    *msg = NUL;
    break;
  }
  return msg;
}

/// Calls "callback" with API values: a Lua callback gets "args" directly, a Vimscript one gets
/// them converted (and its result converted back).
///
/// @param  args   Arguments; their LuaRefs are not taken.
/// @param  arena  Allocates "*ret" (NULL: allocate it, free it with api_free_object()).
/// @param[out]  ret  The return value, NIL if the callback returned nothing.
/// @return whether the callback was called (no error).
bool callback_call_api(Callback *callback, Array args, Arena *arena, Object *ret)
  FUNC_ATTR_NONNULL_ARG(1, 4)
{
  *ret = NIL;
  if (callback->type == kCallbackNone) {
    return false;
  }
  if (callback->type != kCallbackLua) {
    return callback_call_vim(callback, args, arena, ret);
  }
  if (!callback_enter()) {
    return false;
  }
  Error err = ERROR_INIT;
  *ret = nlua_call_ref(callback->data.luaref, NULL, args, kRetObject, arena, &err);
  callback_leave();
  if (ERROR_SET(&err)) {
    semsg_multiline("emsg", "E5108: %s", err.msg);
    api_clear_error(&err);
    *ret = NIL;
    return false;
  }
  return true;
}
