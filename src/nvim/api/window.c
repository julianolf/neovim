#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>

#include "lua.h"
#include "nvim/api/keysets_defs.h"
#include "nvim/api/private/defs.h"
#include "nvim/api/private/dispatch.h"
#include "nvim/api/private/helpers.h"
#include "nvim/api/private/validate.h"
#include "nvim/api/window.h"
#include "nvim/autocmd.h"
#include "nvim/buffer.h"
#include "nvim/buffer_defs.h"
#include "nvim/context.h"
#include "nvim/cursor.h"
#include "nvim/diff.h"
#include "nvim/drawscreen.h"
#include "nvim/errors.h"
#include "nvim/eval/window.h"
#include "nvim/ex_docmd.h"
#include "nvim/fold.h"
#include "nvim/gettext_defs.h"
#include "nvim/globals.h"
#include "nvim/highlight.h"
#include "nvim/highlight_group.h"
#include "nvim/lua/executor.h"
#include "nvim/mbyte.h"
#include "nvim/memline.h"
#include "nvim/memory_defs.h"
#include "nvim/message.h"
#include "nvim/move.h"
#include "nvim/option_vars.h"
#include "nvim/plines.h"
#include "nvim/pos_defs.h"
#include "nvim/search.h"
#include "nvim/tag.h"
#include "nvim/types_defs.h"
#include "nvim/window.h"

#include "api/window.c.generated.h"  // IWYU pragma: keep

/// Gets the current buffer in a window
///
/// @param win   |window-ID|, or 0 for current window
/// @param[out] err Error details, if any
/// @return Buffer id
Buffer nvim_win_get_buf(Window win, Error *err)
  FUNC_API_SINCE(1)
{
  win_T *w = find_window_by_handle(win, err);

  if (!w) {
    return 0;
  }

  return w->w_buffer->handle;
}

/// Sets the current buffer in a window.
///
/// Note: As a side-effect, this executes |BufEnter| and |BufLeave| autocommands.
/// @param win   |window-ID|, or 0 for current window
/// @param buf   Buffer id
/// @param[out] err Error details, if any
void nvim_win_set_buf(Window win, Buffer buf, Error *err)
  FUNC_API_SINCE(5)
  FUNC_API_TEXTLOCK
{
  win_T *w = find_window_by_handle(win, err);
  if (!w) {
    return;
  }
  buf_T *b = find_buffer_by_handle(buf, err);
  if (!b) {
    return;
  }

  // 'winfixbuf' on the cmdwin window prevents replacing its buffer; no
  // separate cmdwin guard needed.
  win_set_buf(w, b, err);
}

/// Gets the (1,0)-indexed, buffer-relative cursor position for a given window
/// (different windows showing the same buffer have independent cursor
/// positions). |api-indexing|
///
/// @see |getcurpos()|
///
/// @param win   |window-ID|, or 0 for current window
/// @param[out] err Error details, if any
/// @return (row, col) tuple
ArrayOf(Integer, 2) nvim_win_get_cursor(Window win, Arena *arena, Error *err)
  FUNC_API_SINCE(1)
{
  Array rv = ARRAY_DICT_INIT;
  win_T *w = find_window_by_handle(win, err);

  if (w) {
    rv = arena_array(arena, 2);
    ADD_C(rv, INTEGER_OBJ(w->w_cursor.lnum));
    ADD_C(rv, INTEGER_OBJ(w->w_cursor.col));
  }

  return rv;
}

/// Sets the (1,0)-indexed cursor position (byte offset) in the window. |api-indexing|
/// This scrolls the window even if it is not the current one.
///
/// @param win   |window-ID|, or 0 for current window
/// @param pos      (row, col) tuple representing the new position
/// @param[out] err Error details, if any
void nvim_win_set_cursor(Window win, ArrayOf(Integer, 2) pos, Error *err)
  FUNC_API_SINCE(1)
{
  win_T *w = find_window_by_handle(win, err);

  if (!w) {
    return;
  }

  VALIDATE_EXP(!(pos.size != 2 || pos.items[0].type != kObjectTypeInteger
                 || pos.items[1].type != kObjectTypeInteger), "pos", "[row, col] array", NULL, {
    return;
  });

  int64_t row = pos.items[0].data.integer;
  int64_t col = pos.items[1].data.integer;

  VALIDATE_RANGE(!(row <= 0 || row > w->w_buffer->b_ml.ml_line_count), "cursor line", {
    return;
  });

  VALIDATE_RANGE(!(col > MAXCOL || col < 0), "cursor column", {
    return;
  });

  w->w_cursor.lnum = (linenr_T)row;
  w->w_cursor.col = (colnr_T)col;
  w->w_cursor.coladd = 0;
  // When column is out of range silently correct it.
  check_cursor_col(w);

  // Make sure we stick in this column.
  w->w_set_curswant = true;

  // make sure cursor is in visible range and
  // cursorcolumn and cursorline are updated even if w != curwin
  CtxSwitch switchwin;
  if (ctx_switch(&switchwin, w, NULL, NULL, kCtxNoEvents | kCtxNoDisplay)) {
    update_topline(curwin);
    validate_cursor(curwin);
  }
  ctx_restore(&switchwin);

  redraw_later(w, UPD_VALID);
  w->w_redr_status = true;
}

/// Gets the window height
///
/// @param win   |window-ID|, or 0 for current window
/// @param[out] err Error details, if any
/// @return Height as a count of rows
Integer nvim_win_get_height(Window win, Error *err)
  FUNC_API_SINCE(1)
{
  win_T *w = find_window_by_handle(win, err);

  if (!w) {
    return 0;
  }

  return w->w_height;
}

/// Gets the window width
///
/// @param win   |window-ID|, or 0 for current window
/// @param[out] err Error details, if any
/// @return Width as a count of columns
Integer nvim_win_get_width(Window win, Error *err)
  FUNC_API_SINCE(1)
{
  win_T *w = find_window_by_handle(win, err);

  if (!w) {
    return 0;
  }

  return w->w_width;
}

/// Gets a window-scoped (w:) variable
///
/// @param win   |window-ID|, or 0 for current window
/// @param name     Variable name
/// @param[out] err Error details, if any
/// @return Variable value
Object nvim_win_get_var(Window win, String name, Arena *arena, Error *err)
  FUNC_API_SINCE(1)
{
  win_T *w = find_window_by_handle(win, err);

  if (!w) {
    return (Object)OBJECT_INIT;
  }

  return dict_get_value(w->w_vars, name, arena, err);
}

/// Sets a window-scoped (w:) variable
///
/// @param win   |window-ID|, or 0 for current window
/// @param name     Variable name
/// @param value    Variable value
/// @param[out] err Error details, if any
void nvim_win_set_var(Window win, String name, Object value, Error *err)
  FUNC_API_SINCE(1)
{
  win_T *w = find_window_by_handle(win, err);

  if (!w) {
    return;
  }

  dict_set_var(w->w_vars, name, value, false, false, NULL, err);
}

/// Removes a window-scoped (w:) variable
///
/// @param win   |window-ID|, or 0 for current window
/// @param name     Variable name
/// @param[out] err Error details, if any
void nvim_win_del_var(Window win, String name, Error *err)
  FUNC_API_SINCE(1)
{
  win_T *w = find_window_by_handle(win, err);

  if (!w) {
    return;
  }

  dict_set_var(w->w_vars, name, NIL, true, false, NULL, err);
}

/// Gets the window position in display cells. First position is zero.
///
/// @param win   |window-ID|, or 0 for current window
/// @param[out] err Error details, if any
/// @return (row, col) tuple with the window position
ArrayOf(Integer, 2) nvim_win_get_position(Window win, Arena *arena, Error *err)
  FUNC_API_SINCE(1)
{
  Array rv = ARRAY_DICT_INIT;
  win_T *w = find_window_by_handle(win, err);

  if (w) {
    rv = arena_array(arena, 2);
    ADD_C(rv, INTEGER_OBJ(w->w_winrow));
    ADD_C(rv, INTEGER_OBJ(w->w_wincol));
  }

  return rv;
}

/// Gets the window tabpage
///
/// @param win   |window-ID|, or 0 for current window
/// @param[out] err Error details, if any
/// @return Tabpage that contains the window
Tabpage nvim_win_get_tabpage(Window win, Error *err)
  FUNC_API_SINCE(1)
{
  Tabpage rv = 0;
  win_T *w = find_window_by_handle(win, err);

  if (w) {
    rv = win_find_tabpage(w)->handle;
  }

  return rv;
}

/// Gets the window number
///
/// @param win   |window-ID|, or 0 for current window
/// @param[out] err Error details, if any
/// @return Window number
Integer nvim_win_get_number(Window win, Error *err)
  FUNC_API_SINCE(1)
{
  int rv = 0;
  win_T *w = find_window_by_handle(win, err);

  if (!w) {
    return rv;
  }

  int tabnr;
  win_get_tabwin(w->handle, &tabnr, &rv);

  return rv;
}

/// Checks if a window is valid
///
/// @param win |window-ID|, or 0 for current window
/// @return true if the window is valid, false otherwise
Boolean nvim_win_is_valid(Window win)
  FUNC_API_SINCE(1)
{
  Error stub = ERROR_INIT;
  Boolean ret = find_window_by_handle(win, &stub) != NULL;
  api_clear_error(&stub);
  return ret;
}

/// Gets `win_is_bottom()`.
///
/// @nodoc
Boolean nvim__win_is_bottom(Window win, Error *err)
{
  win_T *wp = find_window_by_handle(win, err);
  return wp != NULL && win_is_bottom(wp);
}

/// Closes the window and hides the buffer it contains (like |:hide| with a |window-ID|; unrelated
/// to the `hide` flag of |nvim_open_win()|, |nvim_win_get_config()|).
///
/// Compare |:close| and |nvim_win_close()|, which close the buffer instead of hiding it.
///
/// @param win   |window-ID|, or 0 for current window
/// @param[out] err Error details, if any
void nvim_win_hide(Window win, Error *err)
  FUNC_API_SINCE(7)
  FUNC_API_TEXTLOCK
{
  win_T *w = find_window_by_handle(win, err);
  if (!w) {
    return;
  }

  tabpage_T *tabpage = win_find_tabpage(w);
  TRY_WRAP(err, {
    // Never close the autocommand window.
    if (is_ctx_win(w)) {
      emsg(_(e_autocmd_close));
    } else if (tabpage == curtab) {
      win_close(w, false, false);
    } else {
      win_close_othertab(w, false, tabpage, false);
    }
  });
}

/// Closes the window (like |:close| with a |window-ID|).
///
/// @param win   |window-ID|, or 0 for current window
/// @param force    Behave like `:close!` The last window of a buffer with
///                 unwritten changes can be closed. The buffer will become
///                 hidden, even if 'hidden' is not set.
/// @param[out] err Error details, if any
void nvim_win_close(Window win, Boolean force, Error *err)
  FUNC_API_SINCE(6)
  FUNC_API_TEXTLOCK
{
  win_T *w = find_window_by_handle(win, err);
  if (!w) {
    return;
  }

  tabpage_T *tabpage = win_find_tabpage(w);
  TRY_WRAP(err, {
    ex_win_close(force, w, tabpage == curtab ? NULL : tabpage);
  });
}

/// Calls function `fn` in the context of window `win` and returns its result (may be multiple
/// values).
///
/// @see |win_execute()|
/// @see |nvim_buf_call()|
///
/// @param win  |window-ID|, or 0 for current window.
/// @param fn   Lua function to call inside the window.
/// @param err  Error details, if any.
/// @return     Value(s) returned by `fn()`.
Object nvim_win_call(Window win, LuaRef fn, lua_State *lstate, Error *err)
  FUNC_API_SINCE(7)
  FUNC_API_LUA_ONLY
{
  win_T *w = find_window_by_handle(win, err);
  if (!w) {
    return NIL;
  }
  tabpage_T *tabpage = win_find_tabpage(w);

  TRY_WRAP(err, {
    CtxSwitch cs = { 0 };
    if (ctx_switch(&cs, w, tabpage, NULL, kCtxNoDisplay | kCtxKeepCwd | kCtxValidate)) {
      Array args = ARRAY_DICT_INIT;
      nlua_call_ref(fn, NULL, args, kRetMultiStack, NULL, err);
    }
    ctx_restore(&cs);
  });
  return NIL;  // kRetMultiStack: values are already on the lua stack
}

/// Set highlight namespace for a window. This will use highlights defined with
/// |nvim_set_hl()| for this namespace, but fall back to global highlights (ns=0) when
/// missing.
///
/// This takes precedence over the 'winhighlight' option.
///
/// @param win
/// @param ns_id the namespace to use
/// @param[out] err Error details, if any
void nvim_win_set_hl_ns(Window win, Integer ns_id, Error *err)
  FUNC_API_SINCE(10)
{
  win_T *w = find_window_by_handle(win, err);
  if (!w) {
    return;
  }

  // -1 is allowed as inherit global namespace
  VALIDATE_S((ns_id >= -1), "namespace", "", {
    return;
  });

  w->w_ns_hl = (NS)ns_id;
  w->w_hl_needs_update = true;
  redraw_later(w, UPD_NOT_VALID);
}

/// Computes the number of screen lines occupied by a range of text in a given window.
/// Works for off-screen text and takes folds into account.
///
/// Diff filler or virtual lines above a line are counted as a part of that line,
/// unless the line is on "start_row" and "start_vcol" is specified.
///
/// Diff filler or virtual lines below the last buffer line are counted in the result
/// when "end_row" is omitted.
///
/// Line indexing is similar to |nvim_buf_get_text()|.
///
/// @param win  |window-ID|, or 0 for current window.
/// @param opts    Optional parameters:
///                - end_row: Ending line index, 0-based inclusive.
///                           When omitted end at the very bottom.
///                - end_vcol: Ending virtual column index on "end_row",
///                            0-based exclusive, rounded up to full screen lines.
///                            When 0 only include diff filler and virtual lines above
///                            "end_row". When omitted include the whole line.
///                - max_height: Don't add the height of lines below the row
///                              for which this height is reached. Useful to e.g. limit the
///                              height to the window height, avoiding unnecessary work. Or
///                              to find out how many buffer lines beyond "start_row" take
///                              up a certain number of logical lines (returned in
///                              "end_row" and "end_vcol").
///                - start_row: Starting line index, 0-based inclusive.
///                             When omitted start at the very top.
///                - start_vcol: Starting virtual column index on "start_row",
///                              0-based inclusive, rounded down to full screen lines.
///                              When omitted include the whole line.
/// @return  Dict containing text height information, with these keys:
///          - all: The total number of screen lines occupied by the range.
///          - fill: The number of diff filler or virtual lines among them.
///          - end_row: The row on which the returned height is reached (first row of
///            a closed fold).
///          - end_vcol: Ending virtual column in "end_row" where "max_height" or the returned
///            height is reached. 0 if "end_row" is a closed fold.
///
/// @see |virtcol()| for text width.
DictAs(win_text_height_ret) nvim_win_text_height(Window win, Dict(win_text_height) *opts,
                                                 Arena *arena, Error *err)
  FUNC_API_SINCE(12)
{
  Dict rv = arena_dict(arena, 2);

  win_T *const w = find_window_by_handle(win, err);
  if (!w) {
    return rv;
  }
  buf_T *const buf = w->w_buffer;
  const linenr_T line_count = buf->b_ml.ml_line_count;

  linenr_T start_lnum = 1;
  linenr_T end_lnum = line_count;
  int64_t start_vcol = -1;
  int64_t end_vcol = -1;

  bool oob = false;

  if (HAS_KEY(opts, win_text_height, start_row)) {
    start_lnum = (linenr_T)normalize_index(buf, opts->start_row, false, &oob);
  }

  if (HAS_KEY(opts, win_text_height, end_row)) {
    end_lnum = (linenr_T)normalize_index(buf, opts->end_row, false, &oob);
  }

  VALIDATE(!oob, "%s", "Line index out of bounds", {
    return rv;
  });
  VALIDATE((start_lnum <= end_lnum), "%s", "'start_row' is higher than 'end_row'", {
    return rv;
  });

  if (HAS_KEY(opts, win_text_height, start_vcol)) {
    VALIDATE(HAS_KEY(opts, win_text_height, start_row),
             "%s", "'start_vcol' specified without 'start_row'", {
      return rv;
    });
    start_vcol = opts->start_vcol;
    VALIDATE_RANGE((start_vcol >= 0 && start_vcol <= MAXCOL), "start_vcol", {
      return rv;
    });
  }

  if (HAS_KEY(opts, win_text_height, end_vcol)) {
    VALIDATE(HAS_KEY(opts, win_text_height, end_row),
             "%s", "'end_vcol' specified without 'end_row'", {
      return rv;
    });
    end_vcol = opts->end_vcol;
    VALIDATE_RANGE((end_vcol >= 0 && end_vcol <= MAXCOL), "end_vcol", {
      return rv;
    });
  }

  int64_t max = INT64_MAX;
  if (HAS_KEY(opts, win_text_height, max_height)) {
    VALIDATE_RANGE(opts->max_height > 0, "max_height", {
      return rv;
    });
    max = opts->max_height;
  }

  if (start_lnum == end_lnum && start_vcol >= 0 && end_vcol >= 0) {
    VALIDATE((start_vcol <= end_vcol), "%s", "'start_vcol' is higher than 'end_vcol'", {
      return rv;
    });
  }

  int64_t fill = 0;
  int64_t all = win_text_height(w, start_lnum, start_vcol, &end_lnum, &end_vcol, &fill, max, false);
  if (!HAS_KEY(opts, win_text_height, end_row)) {
    const int64_t end_fill = win_get_fill(w, line_count + 1);
    fill += end_fill;
    all += end_fill;
  }
  PUT_C(rv, "all", INTEGER_OBJ(all));
  PUT_C(rv, "fill", INTEGER_OBJ(fill));
  PUT_C(rv, "end_row", INTEGER_OBJ(end_lnum - 1));
  PUT_C(rv, "end_vcol", INTEGER_OBJ(end_vcol));
  return rv;
}

/// Resizes a window, anchored to a given edge.
///
/// The window first takes space from the non-anchored side, and only then from the anchored side.
/// The "anchor" decides the fixed edge, so a window can grow or shrink in any direction.
///
/// Can set height, width (only for a vertical split), or both. The "anchor" applies to the matching
/// axis (top/bottom for height, left/right for width); the other axis uses its default anchor.
///
/// @param win        |window-ID|, or 0 for current window
/// @param width      New width (columns), or -1 for "no change".
/// @param height     New height (rows), or -1 for "no change".
/// @param opts       Optional parameters.
///                     - anchor: Edge that stays fixed while the opposite edge moves; the
///                       neighbor on the moving side is resized first. One of:
///                       - "top" (default) or "bottom"
///                       - "left" (default) or "right"
/// @param[out] err Error details, if any
void nvim_win_resize(Window win, Integer width, Integer height, Dict(win_resize) *opts, Error *err)
  FUNC_API_SINCE(15)
{
  win_T *w = find_window_by_handle(win, err);

  if (!w) {
    return;
  }

  VALIDATE_EXP((height >= 0 || height == -1), "height", "non-negative number or -1", NULL, {
    return;
  });
  VALIDATE_EXP((width >= 0 || width == -1), "width", "non-negative number or -1", NULL, {
    return;
  });

  VALIDATE_R((height >= 0 || width >= 0), "'height' or 'width'", {
    return;
  });

  // default anchors
  bool from_top = true;
  bool from_left = true;

  if (HAS_KEY(opts, win_resize, anchor)) {
    char *anchor = opts->anchor.data;
    bool is_height = strequal("top", anchor) || strequal("bottom", anchor);
    bool is_width = strequal("left", anchor) || strequal("right", anchor);

    VALIDATE_EXP(is_height || is_width, "anchor", "\"top\", \"bottom\", \"left\" or \"right\"",
                 anchor, { return; });
    // anchor must match a dimension that is actually being resized.
    VALIDATE_CON(!(is_height && height == -1) && !(is_width && width == -1), anchor,
                 is_width ? "width" : "height", {
      return;
    });

    from_top = !strequal("bottom", anchor);
    from_left = !strequal("right", anchor);
  }
  if (height >= 0) {
    TRY_WRAP(err, win_setheight_win((int)height, w, from_top));
  }
  if (!ERROR_SET(err) && width >= 0) {
    TRY_WRAP(err, win_setwidth_win((int)width, w, from_left));
  }
}

/// Gets information about a window, like |getwininfo()|.
///
/// @param win  |window-ID|, or 0 for current window
/// @param[out] err Error details, if any
/// @return Dict with these keys:
///         - alt_buf: Alternate buffer (|alternate-file|), or 0 if there is none.
///         - bufnr: Buffer shown in the window.
///         - botline: Last complete displayed buffer line.
///         - cursor_wincol: Screen column of the cursor in the window, starting at 1, like
///           |wincol()|.
///         - cursor_winrow: Screen line of the cursor in the window, starting at 1, like
///           |winline()|.
///         - height: Height (excluding winbar and statusline).
///         - leftcol: First column displayed; only used when 'wrap' is off.
///         - loclist: true if showing a location list.
///         - quickfix: true if showing a quickfix or location list.
///         - status_height: Height of the statusline.
///         - tabnr: Tab page number.
///         - terminal: true if showing a terminal buffer.
///         - textoff: Number of columns occupied by any 'foldcolumn', 'signcolumn' and line
///           number in front of the text.
///         - topline: First displayed buffer line.
///         - type: Window type, like |win_gettype()|: "" for a normal window, "autocmd",
///           "command", "loclist", "popup" (floating), "preview" or "quickfix".
///         - width: Width (excluding 'foldcolumn', 'signcolumn' and line numbers).
///         - winbar: 1 if the window has a toolbar, 0 otherwise.
///         - wincol: Leftmost screen column of the window, starting at 1.
///         - winnr: Window number.
///         - winrow: Topmost screen line of the window, starting at 1.
DictAs(win_info) nvim_win_get_info(Window win, Arena *arena, Error *err)
  FUNC_API_SINCE(16)
{
  win_T *wp = find_window_by_handle(win, err);
  if (wp == NULL) {
    return (Dict)ARRAY_DICT_INIT;
  }
  // Like line("w0") and line("w$"): the "w_valid" flags are not reset when moving the cursor.
  update_topline(wp);
  validate_botline_win(wp);
  validate_cursor(wp);
  int tabnr = 0;
  int winnr = 0;
  win_get_tabwin(wp->handle, &tabnr, &winnr);

  Dict rv = arena_dict(arena, 20);
  buf_T *alt = buflist_findnr(wp->w_alt_fnum);
  PUT_C(rv, "alt_buf", INTEGER_OBJ(alt != NULL ? alt->handle : 0));
  PUT_C(rv, "bufnr", INTEGER_OBJ(wp->w_buffer->handle));
  // In silent Ex mode topline and botline are zero.
  PUT_C(rv, "botline", INTEGER_OBJ(wp->w_botline > 0 ? wp->w_botline - 1 : 0));
  PUT_C(rv, "cursor_wincol", INTEGER_OBJ(wp->w_wcol + 1));
  PUT_C(rv, "cursor_winrow", INTEGER_OBJ(wp->w_wrow + 1));
  PUT_C(rv, "height", INTEGER_OBJ(wp->w_view_height));
  PUT_C(rv, "leftcol", INTEGER_OBJ(wp->w_leftcol));
  PUT_C(rv, "loclist", BOOLEAN_OBJ(bt_quickfix(wp->w_buffer) && wp->w_llist_ref != NULL));
  PUT_C(rv, "quickfix", BOOLEAN_OBJ(bt_quickfix(wp->w_buffer)));
  PUT_C(rv, "status_height", INTEGER_OBJ(wp->w_status_height));
  PUT_C(rv, "tabnr", INTEGER_OBJ(tabnr));
  PUT_C(rv, "terminal", BOOLEAN_OBJ(bt_terminal(wp->w_buffer)));
  PUT_C(rv, "textoff", INTEGER_OBJ(win_col_off(wp)));
  PUT_C(rv, "topline", INTEGER_OBJ(wp->w_topline > 0 ? wp->w_topline : 1));
  PUT_C(rv, "type", CSTR_AS_OBJ(win_type(wp)));
  PUT_C(rv, "width", INTEGER_OBJ(wp->w_view_width));
  PUT_C(rv, "winbar", INTEGER_OBJ(wp->w_winbar_height));
  PUT_C(rv, "wincol", INTEGER_OBJ(wp->w_wincol + 1));
  PUT_C(rv, "winnr", INTEGER_OBJ(winnr));
  PUT_C(rv, "winrow", INTEGER_OBJ(wp->w_winrow + 1));
  return rv;
}

/// Gets the screen position of a character in a window, like |screenpos()|. Takes folds,
/// concealed text and wrapping into account.
///
/// @param win  |window-ID|, or 0 for current window
/// @param row  Line, 1-based.
/// @param col  Byte column, 0-based.
/// @param[out] err Error details, if any
/// @return Dict with these keys, 1-based screen positions, all 0 when the character is not
///         shown (a closed fold shows its first character at the fold's line):
///         - col: First screen column of the character.
///         - curscol: Screen column where the cursor would be on the character.
///         - endcol: Last screen column of the character.
///         - row: Screen line.
DictAs(screenpos) nvim_win_get_screenpos(Window win, Integer row, Integer col, Arena *arena,
                                         Error *err)
  FUNC_API_SINCE(16)
{
  win_T *wp = find_window_by_handle(win, err);
  if (wp == NULL) {
    return (Dict)ARRAY_DICT_INIT;
  }
  VALIDATE_RANGE(row >= 1 && row <= wp->w_buffer->b_ml.ml_line_count, "row", {
    return (Dict)ARRAY_DICT_INIT;
  });
  VALIDATE_RANGE(col >= 0 && col <= MAXCOL, "col", {
    return (Dict)ARRAY_DICT_INIT;
  });
  return screenpos_dict(wp, (pos_T){ .lnum = (linenr_T)row, .col = (colnr_T)col }, arena);
}

/// Gets the screen columns that a character takes in a window, like |virtcol()|: tabs, wide
/// characters, 'list' and inline virtual text count.
///
/// @param win  |window-ID|, or 0 for current window
/// @param row  Line, 1-based.
/// @param col  Byte column, 0-based. Past the end of the line means the end of the line.
/// @param[out] err Error details, if any
/// @return `[start, end]`: the first and last screen column of the character, 0-based, counted
///         from the start of the line.
/// @see |nvim_win_get_byte_col()|
ArrayOf(Integer, 2) nvim_win_get_virtcol(Window win, Integer row, Integer col, Arena *arena,
                                         Error *err)
  FUNC_API_SINCE(16)
{
  win_T *wp = find_window_by_handle(win, err);
  if (wp == NULL) {
    return (Array)ARRAY_DICT_INIT;
  }
  buf_T *buf = wp->w_buffer;
  VALIDATE_RANGE(row >= 1 && row <= buf->b_ml.ml_line_count, "row", {
    return (Array)ARRAY_DICT_INIT;
  });
  VALIDATE_RANGE(col >= 0, "col", {
    return (Array)ARRAY_DICT_INIT;
  });
  const colnr_T len = ml_get_buf_len(buf, (linenr_T)row);
  pos_T pos = { .lnum = (linenr_T)row, .col = col > len ? len : (colnr_T)col };
  colnr_T start = 0;
  colnr_T end = 0;
  getvvcol(wp, &pos, &start, NULL, &end, 0);

  Array rv = arena_array(arena, 2);
  ADD_C(rv, INTEGER_OBJ(start));
  ADD_C(rv, INTEGER_OBJ(end));
  return rv;
}

/// Gets the byte column of the character at a screen column in a window, like
/// |virtcol2col()|.
///
/// @param win  |window-ID|, or 0 for current window
/// @param row  Line, 1-based.
/// @param virtcol  Screen column, 0-based, counted from the start of the line. Past the end of
///                 the line means its last character.
/// @param[out] err Error details, if any
/// @return Byte column of the character's first byte, 0-based, or -1 for an empty line.
/// @see |nvim_win_get_virtcol()|
Integer nvim_win_get_byte_col(Window win, Integer row, Integer virtcol, Error *err)
  FUNC_API_SINCE(16)
{
  win_T *wp = find_window_by_handle(win, err);
  if (wp == NULL) {
    return -1;
  }
  VALIDATE_RANGE(row >= 1 && row <= wp->w_buffer->b_ml.ml_line_count, "row", {
    return -1;
  });
  VALIDATE_RANGE(virtcol >= 0 && virtcol < MAXCOL, "virtcol", {
    return -1;
  });
  return virtcol2col(wp, (linenr_T)row, (int)virtcol + 1) - 1;
}

/// Searches the buffer of a window for a pattern, like |search()| with the "n" flag: the cursor
/// does not move. Positions are (1,0)-indexed.
///
/// Example:
/// ```lua
/// -- Move the cursor to the next empty line, wrapping around the end of the buffer.
/// local pos = vim.api.nvim_win_search(0, [[^$]], { wrap = true })
/// if pos[1] then
///   vim.api.nvim_win_set_cursor(0, pos)
/// end
/// ```
///
/// @param win  |window-ID|, or 0 for current window
/// @param pattern  |pattern| to search for. 'magic', 'ignorecase' and 'smartcase' apply.
/// @param opts  Optional parameters.
///              - accept_pos: (boolean, default false) Accept a match at the start position.
///              - backward: (boolean, default false) Search backward.
///              - end_pos: (boolean, default false) Also return the end of the match.
///              - pos: (integer[]) `[row, col]` to start from. Default: the cursor of the window.
///              - wrap: (boolean, default 'wrapscan') Wrap around the end of the buffer.
/// @param[out] err Error details, if any
/// @return `[row, col]` of the start of the match, `[row, col, end_row, end_col]` (end exclusive)
///         with `end_pos`, or an empty array if there is none.
ArrayOf(Integer) nvim_win_search(Window win, String pattern, Dict(win_search) *opts,
                                 Arena *arena, Error *err)
  FUNC_API_SINCE(16)
{
  win_T *wp = find_window_by_handle(win, err);
  if (wp == NULL) {
    return (Array)ARRAY_DICT_INIT;
  }
  VALIDATE(pattern.size > 0, "%s", "'pattern' must not be empty", {
    return (Array)ARRAY_DICT_INIT;
  });

  pos_T pos = wp->w_cursor;
  if (HAS_KEY(opts, win_search, pos)) {
    Array p = opts->pos;
    VALIDATE_EXP(p.size == 2 && p.items[0].type == kObjectTypeInteger
                 && p.items[1].type == kObjectTypeInteger, "pos", "[row, col] array", NULL, {
      return (Array)ARRAY_DICT_INIT;
    });
    VALIDATE_RANGE(p.items[0].data.integer >= 1
                   && p.items[0].data.integer <= wp->w_buffer->b_ml.ml_line_count, "pos", {
      return (Array)ARRAY_DICT_INIT;
    });
    VALIDATE_RANGE(p.items[1].data.integer >= 0 && p.items[1].data.integer < MAXCOL, "pos", {
      return (Array)ARRAY_DICT_INIT;
    });
    pos = (pos_T){ .lnum = (linenr_T)p.items[0].data.integer,
                   .col = (colnr_T)p.items[1].data.integer };
  }

  const int options = SEARCH_KEEP | (opts->accept_pos ? SEARCH_START : 0);
  const bool save_p_ws = p_ws;
  if (HAS_KEY(opts, win_search, wrap)) {
    p_ws = opts->wrap;
  }
  int found = FAIL;
  pos_T end_pos = { 0 };
  TRY_WRAP(err, {
    CtxSwitch switchwin;
    if (ctx_switch(&switchwin, wp, NULL, NULL, kCtxNoEvents | kCtxNoDisplay)) {
      searchit_arg_T sia = { 0 };
      found = searchit(curwin, curbuf, &pos, &end_pos, opts->backward ? BACKWARD : FORWARD,
                       pattern.data, pattern.size, 1, options, RE_SEARCH, p_magic, &sia);
    }
    ctx_restore(&switchwin);
  });
  p_ws = save_p_ws;
  if (found == FAIL || ERROR_SET(err)) {
    return (Array)ARRAY_DICT_INIT;
  }

  Array rv = arena_array(arena, 4);
  ADD_C(rv, INTEGER_OBJ(pos.lnum));
  ADD_C(rv, INTEGER_OBJ(pos.col));
  if (opts->end_pos) {
    ADD_C(rv, INTEGER_OBJ(end_pos.lnum));
    ADD_C(rv, INTEGER_OBJ(end_pos.col));
  }
  return rv;
}

/// Validates a 1-based line number of the buffer of a window.
static bool valid_win_row(win_T *wp, Integer row, Error *err)
{
  VALIDATE_RANGE(row >= 1 && row <= wp->w_buffer->b_ml.ml_line_count, "row", {
    return false;
  });
  return true;
}

/// Gets the fold level of a line in a window, like |foldlevel()|: 0 when it is not in a fold.
///
/// @param win  |window-ID|, or 0 for current window
/// @param row  Line number (1-based).
/// @param[out] err Error details, if any
/// @return Fold level, or -1 while the folds are being updated.
Integer nvim_win_get_foldlevel(Window win, Integer row, Error *err)
  FUNC_API_SINCE(16)
{
  win_T *wp = find_window_by_handle(win, err);
  if (wp == NULL || !valid_win_row(wp, row, err)) {
    return 0;
  }
  int level = 0;
  CtxSwitch switchwin;
  if (ctx_switch(&switchwin, wp, NULL, NULL, kCtxNoEvents | kCtxNoDisplay)) {
    level = fold_level((linenr_T)row);
  }
  ctx_restore(&switchwin);
  return level;
}

/// Gets the text shown for the closed fold at a line of a window, like |foldtextresult()|.
///
/// @param win  |window-ID|, or 0 for current window
/// @param row  Line number (1-based).
/// @param[out] err Error details, if any
/// @return The fold text, or "" when the line is not in a closed fold.
String nvim_win_get_foldtext(Window win, Integer row, Arena *arena, Error *err)
  FUNC_API_SINCE(16)
{
  win_T *wp = find_window_by_handle(win, err);
  if (wp == NULL || !valid_win_row(wp, row, err)) {
    return (String)STRING_INIT;
  }
  char *text = fold_text(wp, (linenr_T)row);
  if (text == NULL) {
    return (String)STRING_INIT;
  }
  String rv = arena_string(arena, cstr_as_string(text));
  xfree(text);
  return rv;
}

/// Gets the |diff-mode| state of a line of a window: the filler lines above it and the
/// highlight groups used to show it, like |diff_filler()| and |diff_hlID()|.
///
/// @param win  |window-ID|, or 0 for current window
/// @param row  Line number (1-based). One past the last line gives the filler lines below it.
/// @param[out] err Error details, if any
/// @return Dict with these keys:
///         - changes: (dict[]) Changed text in a changed line, with "start_col" and "end_col"
///           (0-based, end exclusive) and "hl_group" ("DiffText" or "DiffTextAdd").
///         - filler: (integer) Number of filler lines above the line.
///         - hl_group: (string) "DiffAdd" for an added line, "DiffChange" for a changed line,
///           or "" when the line is not changed.
DictAs(win_diff) nvim_win_get_diff(Window win, Integer row, Arena *arena, Error *err)
  FUNC_API_SINCE(16)
{
  win_T *wp = find_window_by_handle(win, err);
  if (wp == NULL) {
    return (Dict)ARRAY_DICT_INIT;
  }
  VALIDATE_RANGE(row >= 1 && row <= wp->w_buffer->b_ml.ml_line_count + 1, "row", {
    return (Dict)ARRAY_DICT_INIT;
  });
  linenr_T lnum = (linenr_T)row;
  Dict rv = arena_dict(arena, 3);
  PUT_C(rv, "filler", INTEGER_OBJ(MAX(0, diff_check_fill(wp, lnum))));

  hlf_T hlf = (hlf_T)0;
  Array changes = ARRAY_DICT_INIT;
  if (lnum <= wp->w_buffer->b_ml.ml_line_count) {
    int linestatus = 0;
    diff_check_with_linestatus(wp, lnum, &linestatus);
    if (linestatus == -1) {
      diffline_T diffline = { 0 };
      if (diff_find_change(wp, lnum, &diffline)) {
        hlf = HLF_ADD;
      } else {
        hlf = HLF_CHD;
        colnr_T len = ml_get_buf_len(wp->w_buffer, lnum);
        changes = arena_array(arena, (size_t)diffline.num_changes);
        for (int i = 0; i < diffline.num_changes; i++) {
          int start;
          int end;
          bool added = diff_change_parse(&diffline, &diffline.changes[i], &start, &end);
          Dict change = arena_dict(arena, 3);
          PUT_C(change, "start_col", INTEGER_OBJ(MIN(start, len)));
          PUT_C(change, "end_col", INTEGER_OBJ(MIN(end, len)));
          PUT_C(change, "hl_group", CSTR_AS_OBJ(hlf_names[added ? HLF_TXA : HLF_TXD]));
          ADD_C(changes, DICT_OBJ(change));
        }
      }
    } else if (linestatus < 0) {
      hlf = HLF_ADD;
    }
  }
  PUT_C(rv, "changes", ARRAY_OBJ(changes));
  PUT_C(rv, "hl_group", CSTR_AS_OBJ(hlf == 0 ? "" : hlf_names[hlf]));
  return rv;
}

/// Gets the matches of a window (|:match|, |matchadd()|, |matchaddpos()|), like |getmatches()|.
///
/// @param win  |window-ID|, or 0 for current window
/// @param[out] err Error details, if any
/// @return List of dicts with these keys:
///         - conceal: (string?) Conceal character.
///         - hl_group: (string) Highlight group.
///         - id: (integer) Match id.
///         - pattern: (string?) |pattern| of a match from |:match| or |matchadd()|.
///         - pos: (array?) Positions of a match from |matchaddpos()|: `[row]` for a whole
///           line, or `[row, col, len]` (1-based col, length in bytes).
///         - priority: (integer) Priority.
ArrayOf(DictAs(win_match)) nvim_win_get_matches(Window win, Arena *arena, Error *err)
  FUNC_API_SINCE(16)
{
  win_T *wp = find_window_by_handle(win, err);
  if (wp == NULL) {
    return (Array)ARRAY_DICT_INIT;
  }
  size_t n = 0;
  for (matchitem_T *cur = wp->w_match_head; cur != NULL; cur = cur->mit_next) {
    n++;
  }
  Array rv = arena_array(arena, n);
  for (matchitem_T *cur = wp->w_match_head; cur != NULL; cur = cur->mit_next) {
    Dict m = arena_dict(arena, 5);
    PUT_C(m, "hl_group", CSTR_AS_OBJ(syn_id2name(cur->mit_hlg_id)));
    PUT_C(m, "id", INTEGER_OBJ(cur->mit_id));
    PUT_C(m, "priority", INTEGER_OBJ(cur->mit_priority));
    if (cur->mit_match.regprog == NULL) {
      int count = 0;
      while (count < cur->mit_pos_count && cur->mit_pos_array[count].lnum != 0) {
        count++;
      }
      Array pos = arena_array(arena, (size_t)count);
      for (int i = 0; i < count; i++) {
        llpos_T *llpos = &cur->mit_pos_array[i];
        Array p = arena_array(arena, 3);
        ADD_C(p, INTEGER_OBJ(llpos->lnum));
        if (llpos->col > 0) {
          ADD_C(p, INTEGER_OBJ(llpos->col));
          ADD_C(p, INTEGER_OBJ(llpos->len));
        }
        ADD_C(pos, ARRAY_OBJ(p));
      }
      PUT_C(m, "pos", ARRAY_OBJ(pos));
    } else {
      PUT_C(m, "pattern", CSTR_AS_OBJ(cur->mit_pattern));
    }
    if (cur->mit_conceal_char) {
      char buf[MB_MAXCHAR + 1];
      int len = utf_char2bytes(cur->mit_conceal_char, buf);
      PUT_C(m, "conceal", STRING_OBJ(arena_string(arena, cbuf_as_string(buf, (size_t)len))));
    }
    ADD_C(rv, DICT_OBJ(m));
  }
  return rv;
}

/// Gets the |tag-stack| of a window, like |gettagstack()|. Positions are (1,0)-indexed.
///
/// @param win  |window-ID|, or 0 for current window
/// @param[out] err Error details, if any
/// @return Dict with these keys:
///         - curidx: (integer) Index (1-based) of the current entry, one past the last when at
///           the top.
///         - items: (dict[]) Entries, oldest first:
///           - buf: (integer) Buffer of the tag match.
///           - from: (integer[]) `[buf, row, col, coladd]` of the cursor before the jump.
///           - matchnr: (integer) Number of the tag match.
///           - tagname: (string) Name of the tag.
///           - user_data: (string) Data set by 'tagfunc', if any.
///         - length: (integer) Number of entries.
DictAs(tagstack) nvim_win_get_tagstack(Window win, Arena *arena, Error *err)
  FUNC_API_SINCE(16)
{
  win_T *wp = find_window_by_handle(win, err);
  if (wp == NULL) {
    return (Dict)ARRAY_DICT_INIT;
  }
  Dict d = get_tagstack(wp, arena);
  Array items = d.items[2].value.data.array;  // "length", "curidx", "items"
  for (size_t i = 0; i < items.size; i++) {
    Dict item = items.items[i].data.dict;
    for (size_t j = 0; j < item.size; j++) {
      if (strequal(item.items[j].key.data, "bufnr")) {
        item.items[j].key = STATIC_CSTR_AS_STRING("buf");
      } else if (strequal(item.items[j].key.data, "from")) {
        Object *col = &item.items[j].value.data.array.items[2];
        if (col->data.integer != MAXCOL) {
          col->data.integer--;
        }
      }
    }
  }
  return d;
}

/// Sets the |tag-stack| of a window, like |settagstack()|. Positions are (1,0)-indexed.
///
/// @param win    |window-ID|, or 0 for current window
/// @param items  Entries to add, dicts with the keys of the "items" of
///               |nvim_win_get_tagstack()|; `tagname` and `from` are required. A `from` buffer
///               of 0 is the current buffer.
/// @param opts   Optional parameters.
///               - action: (string, default "replace") How to add {items}: "replace" the whole
///                 stack, "append" them, or "truncate" the stack after the current entry
///                 first.
///               - curidx: (integer) Set the current entry (1-based) before adding {items}.
/// @param[out] err Error details, if any
void nvim_win_set_tagstack(Window win, ArrayOf(Dict) items, Dict(set_tagstack) *opts, Arena *arena,
                           Error *err)
  FUNC_API_SINCE(16)
{
  win_T *wp = find_window_by_handle(win, err);
  if (wp == NULL) {
    return;
  }
  int action = 'r';
  if (HAS_KEY(opts, set_tagstack, action)) {
    const char *a = opts->action.data;
    if (strequal(a, "append")) {
      action = 'a';
    } else if (strequal(a, "truncate")) {
      action = 't';
    } else {
      VALIDATE_S(strequal(a, "replace"), "action", a, {
        return;
      });
    }
  }
  for (size_t i = 0; i < items.size; i++) {
    VALIDATE_EXP(items.items[i].type == kObjectTypeDict, "items item", "Dict",
                 api_typename(items.items[i].type), {
      return;
    });
    Dict item = items.items[i].data.dict;
    for (size_t j = 0; j < item.size; j++) {
      if (strequal(item.items[j].key.data, "buf")) {
        item.items[j].key = STATIC_CSTR_AS_STRING("bufnr");
      } else if (strequal(item.items[j].key.data, "from")) {
        Object *from = &item.items[j].value;
        VALIDATE_EXP(from->type == kObjectTypeArray && from->data.array.size >= 3
                     && from->data.array.items[2].type == kObjectTypeInteger,
                     "from", "[buf, row, col]", api_typename(from->type), {
          return;
        });
        from->data.array.items[2].data.integer++;
      }
    }
  }
  Dict d = arena_dict(arena, 2);
  PUT_C(d, "items", ARRAY_OBJ(items));
  if (HAS_KEY(opts, set_tagstack, curidx)) {
    PUT_C(d, "curidx", INTEGER_OBJ(opts->curidx));
  }
  TRY_WRAP(err, {
    set_tagstack(wp, d, action);
  });
}

/// Gets the closed fold that a line is in, like |foldclosed()| and |foldclosedend()|.
///
/// @param win  |window-ID|, or 0 for current window
/// @param row  Line, 1-based.
/// @param[out] err Error details, if any
/// @return `[first, last]` lines of the closed fold, or an empty array when the line is not in
///         a closed fold.
ArrayOf(Integer) nvim_win_get_closed_fold(Window win, Integer row, Arena *arena, Error *err)
  FUNC_API_SINCE(16)
{
  win_T *wp = find_window_by_handle(win, err);
  if (wp == NULL) {
    return (Array)ARRAY_DICT_INIT;
  }
  VALIDATE_RANGE(row >= 1 && row <= wp->w_buffer->b_ml.ml_line_count, "row", {
    return (Array)ARRAY_DICT_INIT;
  });
  linenr_T first;
  linenr_T last;
  if (!hasFoldingWin(wp, (linenr_T)row, &first, &last, false, NULL)) {
    return (Array)ARRAY_DICT_INIT;
  }
  Array rv = arena_array(arena, 2);
  ADD_C(rv, INTEGER_OBJ(first));
  ADD_C(rv, INTEGER_OBJ(last));
  return rv;
}

/// Gets the view of a window: its cursor and scroll position, like |winsaveview()|.
/// Restore it with |nvim_win_set_view()|.
///
/// Example:
/// ```lua
/// local view = vim.api.nvim_win_get_view(0)
/// vim.cmd('keepjumps keeppatterns %s/\\s\\+$//e')
/// vim.api.nvim_win_set_view(0, view)
/// ```
///
/// @param win  |window-ID|, or 0 for current window
/// @param[out] err Error details, if any
/// @return Dict with these keys:
///         - col: Cursor column, 0-based byte index.
///         - coladd: Cursor column offset for 'virtualedit'.
///         - curswant: Column the cursor wants to be in when moving vertically.
///         - leftcol: First column displayed; only used when 'wrap' is off.
///         - lnum: Cursor line, 1-based.
///         - skipcol: Columns skipped at the start of the first displayed line.
///         - topfill: Filler lines, for diff mode.
///         - topline: First line in the window.
DictAs(win_view) nvim_win_get_view(Window win, Arena *arena, Error *err)
  FUNC_API_SINCE(16)
{
  win_T *wp = find_window_by_handle(win, err);
  if (wp == NULL) {
    return (Dict)ARRAY_DICT_INIT;
  }
  if (wp->w_set_curswant) {
    validate_virtcol(wp);
    wp->w_curswant = wp->w_virtcol;
    wp->w_set_curswant = false;
  }

  Dict rv = arena_dict(arena, 8);
  PUT_C(rv, "col", INTEGER_OBJ(wp->w_cursor.col));
  PUT_C(rv, "coladd", INTEGER_OBJ(wp->w_cursor.coladd));
  PUT_C(rv, "curswant", INTEGER_OBJ(wp->w_curswant));
  PUT_C(rv, "leftcol", INTEGER_OBJ(wp->w_leftcol));
  PUT_C(rv, "lnum", INTEGER_OBJ(wp->w_cursor.lnum));
  PUT_C(rv, "skipcol", INTEGER_OBJ(wp->w_skipcol));
  PUT_C(rv, "topfill", INTEGER_OBJ(wp->w_topfill));
  PUT_C(rv, "topline", INTEGER_OBJ(wp->w_topline));
  return rv;
}

/// Clamps an API integer to an int-sized value.
static int view_int(Integer n)
{
  return (int)MAX(MIN(n, INT_MAX), INT_MIN);
}

/// Sets the view of a window, as |nvim_win_get_view()| returned it, like |winrestview()|.
/// Keys that are left out keep their value. Positions beyond the buffer are corrected.
///
/// @param win  |window-ID|, or 0 for current window
/// @param view  The view, with the keys |nvim_win_get_view()| returns.
/// @param[out] err Error details, if any
void nvim_win_set_view(Window win, Dict(win_view) *view, Error *err)
  FUNC_API_SINCE(16)
{
  win_T *wp = find_window_by_handle(win, err);
  if (wp == NULL) {
    return;
  }

  if (HAS_KEY(view, win_view, lnum)) {
    wp->w_cursor.lnum = view_int(view->lnum);
  }
  if (HAS_KEY(view, win_view, col)) {
    wp->w_cursor.col = view_int(view->col);
  }
  if (HAS_KEY(view, win_view, coladd)) {
    wp->w_cursor.coladd = view_int(view->coladd);
  }
  if (HAS_KEY(view, win_view, topline)) {
    linenr_T const prev_topline = wp->w_topline;
    set_topline(wp, view_int(view->topline));  // A folded line: its fold start.
    if (wp->w_topline != prev_topline) {
      wp->w_skipcol = 0;  // Keep the skipcol only when the topline didn't change.
    }
  }
  viewstate_T vs;
  save_viewstate(wp, &vs);  // Keys absent from the view keep their value.
  if (HAS_KEY(view, win_view, curswant)) {
    vs.vs_curswant = view_int(view->curswant);
    vs.vs_set_curswant = false;
  }
  if (HAS_KEY(view, win_view, topfill)) {
    vs.vs_topfill = view_int(view->topfill);
  }
  if (HAS_KEY(view, win_view, leftcol)) {
    vs.vs_leftcol = view_int(view->leftcol);
  }
  if (HAS_KEY(view, win_view, skipcol)) {
    vs.vs_skipcol = view_int(view->skipcol);
  }
  restore_viewstate(wp, &vs);

  // The view may name positions beyond the buffer.
  check_cursor(wp);
  changed_window_setting(wp);
  if (wp->w_topline <= 0) {
    wp->w_topline = 1;
  }
  if (wp->w_topline > wp->w_buffer->b_ml.ml_line_count) {
    wp->w_topline = wp->w_buffer->b_ml.ml_line_count;
  }
  check_topfill(wp, true);
}
