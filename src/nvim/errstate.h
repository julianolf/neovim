#pragma once

#include <stdbool.h>

// Implemented in errstate.zig.

bool aborting(void);
bool should_abort(int retcode);
