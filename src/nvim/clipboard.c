// clipboard.c: Functions to handle the clipboard

#include <assert.h>

#include "nvim/api/private/helpers.h"
#include "nvim/ascii_defs.h"
#include "nvim/clipboard.h"
#include "nvim/errors.h"
#include "nvim/globals.h"
#include "nvim/lua/executor.h"
#include "nvim/mcursor.h"
#include "nvim/memory.h"
#include "nvim/message.h"
#include "nvim/option_vars.h"
#include "nvim/register.h"

#include "clipboard.c.generated.h"

// for behavior between start_batch_changes() and end_batch_changes())
static int batch_change_count = 0;           // inside a script
static bool clipboard_delay_update = false;  // delay clipboard update
static bool clipboard_needs_update = false;  // clipboard was updated
static bool clipboard_didwarn = false;

/// Whether the "+" and "*" registers have a clipboard tool (vim._core.clipboard).
///
/// @param throw_if_fast  Give an error, instead of calling Lua, in a fast context.
bool clipboard_available(bool throw_if_fast)
{
  if (throw_if_fast && !nlua_is_deferred_safe()) {
    semsg(e_fast_api_disabled, "Vimscript function");
    return false;
  }
  if (sandbox != 0) {
    return false;  // The clipboard tools are not allowed in the sandbox.
  }
  Object res = nlua_call_module("vim._core.clipboard", "available", (Array)ARRAY_DICT_INIT,
                                kRetNilBool, NULL);
  return LUARET_TRUTHY(res);
}

/// Determine if register `*name` should be used as a clipboard.
/// In an unnamed operation, `*name` is `NUL` and will be adjusted to */+ if
/// `clipboard=unnamed[plus]` is set.
///
/// @param name The name of register, or `NUL` if unnamed.
/// @param quiet Suppress error messages
/// @param writing if we're setting the contents of the clipboard
///
/// @return The yankreg that should be written-to/read-from, or `NULL` if the register isn't
/// a clipboard or provider isn't available.
yankreg_T *adjust_clipboard_name(int *name, bool quiet, bool writing)
{
#define MSG_NO_CLIP "clipboard: No provider. " \
  "Try \":checkhealth\" or \":h clipboard\"."

  yankreg_T *target = NULL;
  bool explicit_cb_reg = (*name == '*' || *name == '+');
  bool implicit_cb_reg = (*name == NUL) && (cb_flags & (kOptCbFlagUnnamed | kOptCbFlagUnnamedplus));
  if (!explicit_cb_reg && !implicit_cb_reg) {
    goto end;
  }

  if (!clipboard_available(false)) {
    if (batch_change_count <= 1 && !quiet
        && (!clipboard_didwarn || (explicit_cb_reg && !redirecting()))) {
      clipboard_didwarn = true;
      // Do NOT error (emsg()) here--if it interrupts :redir we get into
      // a weird state, stuck in "redirect mode".
      msg(MSG_NO_CLIP, 0);
    }
    // ... else, be silent (don't flood during :while, :redir, etc.).
    goto end;
  }

  if (explicit_cb_reg) {
    target = get_y_register(*name == '*' ? STAR_REGISTER : PLUS_REGISTER);
    if (writing && (cb_flags & (*name == '*' ? kOptCbFlagUnnamed : kOptCbFlagUnnamedplus))) {
      clipboard_needs_update = false;
    }
    goto end;
  } else {  // unnamed register: "implicit" clipboard
    if (writing && clipboard_delay_update) {
      // For "set" (copy), defer the clipboard call.
      clipboard_needs_update = true;
      goto end;
    } else if (!writing && clipboard_needs_update) {
      // For "get" (paste), use the internal value.
      goto end;
    }

    if (cb_flags & kOptCbFlagUnnamedplus) {
      *name = (cb_flags & kOptCbFlagUnnamed && writing) ? '"' : '+';
      target = get_y_register(PLUS_REGISTER);
    } else {
      *name = '*';
      target = get_y_register(STAR_REGISTER);
    }
    goto end;
  }

end:
  return target;
}

bool get_clipboard(int name, yankreg_T **target, bool quiet)
{
  const bool implicit = name == NUL;  // clipboard=unnamed[plus]
  // show message on error
  bool errmsg = true;

  yankreg_T *reg = adjust_clipboard_name(&name, quiet, false);
  if (reg == NULL) {
    return false;
  }
  if (mc_replaying()) {  // Multicursor cascade: don't read the provider.
    if (implicit) {
      return false;  // clipboard=unnamed[plus] behaves as (cursor-local) unnamed register.
    }
    *target = reg;  // Explicit "+/"* gets the primary cursor's (cached) clipboard value.
    return true;
  }
  free_register(reg);

  const char regname = (char)name;
  MAXSIZE_TEMP_ARRAY(args, 1);
  ADD_C(args, STRING_OBJ(cbuf_as_string((char *)&regname, 1)));
  Arena arena = ARENA_EMPTY;
  Object result = nlua_call_module("vim._core.clipboard", "get", args, kRetObject, &arena);

  if (result.type != kObjectTypeArray) {
    if (result.type == kObjectTypeUnset
        || (result.type == kObjectTypeInteger && result.data.integer == 0)) {
      // failure has already been indicated by provider
      errmsg = false;
    }
    goto err;
  }

  Array res = result.data.array;
  Array lines;
  if (res.size == 2 && res.items[0].type == kObjectTypeArray) {
    lines = res.items[0].data.array;
    if (res.items[1].type != kObjectTypeString) {
      goto err;
    }
    String regtype = res.items[1].data.string;
    if (regtype.size > 1) {
      goto err;
    }
    switch (regtype.size ? regtype.data[0] : NUL) {
    case 0:
      reg->y_type = kMTUnknown;
      break;
    case 'v':
    case 'c':
      reg->y_type = kMTCharWise;
      break;
    case 'V':
    case 'l':
      reg->y_type = kMTLineWise;
      break;
    case 'b':
    case Ctrl_V:
      reg->y_type = kMTBlockWise;
      break;
    default:
      goto err;
    }
  } else {
    lines = res;
    // provider did not specify regtype, calculate it below
    reg->y_type = kMTUnknown;
  }

  reg->y_array = xcalloc(lines.size, sizeof(String));
  reg->y_size = lines.size;
  reg->y_width = 0;  // Will be updated by update_yankreg_width() below.
  reg->additional_data = NULL;
  reg->timestamp = 0;
  // Timestamp is not saved for clipboard registers because clipboard registers
  // are not saved in the ShaDa file.

  for (size_t i = 0; i < lines.size; i++) {
    if (lines.items[i].type != kObjectTypeString) {
      goto err;
    }
    // A NUL in a register line is stored as NL.
    String line = copy_string(lines.items[i].data.string, NULL);
    memchrsub(line.data, NUL, NL, line.size);
    reg->y_array[i] = line;
  }
  arena_mem_free(arena_finish(&arena));

  if (reg->y_size > 0 && reg->y_array[reg->y_size - 1].size == 0) {
    // a known-to-be charwise yank might have a final linebreak
    // but otherwise there is no line after the final newline
    if (reg->y_type != kMTCharWise) {
      xfree(reg->y_array[reg->y_size - 1].data);
      reg->y_size--;
      if (reg->y_type == kMTUnknown) {
        reg->y_type = kMTLineWise;
      }
    }
  } else {
    if (reg->y_type == kMTUnknown) {
      reg->y_type = kMTCharWise;
    }
  }

  update_yankreg_width(reg);

  *target = reg;
  return true;

err:
  arena_mem_free(arena_finish(&arena));
  if (reg->y_array) {
    for (size_t i = 0; i < reg->y_size; i++) {
      xfree(reg->y_array[i].data);
    }
    xfree(reg->y_array);
  }
  reg->y_array = NULL;
  reg->y_size = 0;
  reg->additional_data = NULL;
  reg->timestamp = 0;
  if (errmsg) {
    emsg("clipboard: provider returned invalid data");
  }
  *target = reg;
  return false;
}

void set_clipboard(int name, yankreg_T *reg)
{
  if (mc_replaying()  // Multicursor cascade never writes the clipboard.
      || !adjust_clipboard_name(&name, false, true)) {
    return;
  }

  Arena arena = ARENA_EMPTY;
  Array lines = arena_array(&arena, reg->y_size + 1);
  for (size_t i = 0; i < reg->y_size; i++) {
    ADD_C(lines, STRING_OBJ(reg->y_array[i]));
  }

  char regtype;
  switch (reg->y_type) {
  case kMTLineWise:
    regtype = 'V';
    ADD_C(lines, STRING_OBJ(STATIC_CSTR_AS_STRING("")));
    break;
  case kMTCharWise:
    regtype = 'v';
    break;
  case kMTBlockWise:
    regtype = 'b';
    ADD_C(lines, STRING_OBJ(STATIC_CSTR_AS_STRING("")));
    break;
  case kMTUnknown:
    abort();
  }

  char regname = (char)name;
  MAXSIZE_TEMP_ARRAY(args, 3);
  ADD_C(args, ARRAY_OBJ(lines));
  ADD_C(args, STRING_OBJ(cbuf_as_string(&regtype, 1)));
  ADD_C(args, STRING_OBJ(cbuf_as_string(&regname, 1)));
  nlua_call_module("vim._core.clipboard", "set", args, kRetNilBool, NULL);
  arena_mem_free(arena_finish(&arena));
}

/// Avoid slow things (clipboard) during batch operations (while/for-loops).
void start_batch_changes(void)
{
  if (++batch_change_count > 1) {
    return;
  }
  clipboard_delay_update = true;
}

/// Counterpart to start_batch_changes().
void end_batch_changes(void)
{
  if (--batch_change_count > 0) {
    // recursive
    return;
  }
  clipboard_delay_update = false;
  if (clipboard_needs_update) {
    // must be before, as set_clipboard will invoke
    // start/end_batch_changes recursively
    clipboard_needs_update = false;
    // unnamed ("implicit" clipboard)
    set_clipboard(NUL, get_y_previous());
  }
}
