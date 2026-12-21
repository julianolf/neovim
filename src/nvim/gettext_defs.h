#pragma once

// Messages are not translated: these mark user-visible strings.
#define _(x) ((char *)(x))  // NOLINT(bugprone-reserved-identifier)
#define N_(x) x
#define NGETTEXT(x, xs, n) ((n) == 1 ? (x) : (xs))
