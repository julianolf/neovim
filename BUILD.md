- **IMPORTANT**: Before upgrading to a new version, **always check for [breaking changes](https://neovim.io/doc/user/news.html#news-breaking).**


## Quick start

1. Install [Zig 0.17.1](https://ziglang.org/download/) and the [platform prerequisites](#build-prerequisites).
2. `git clone https://github.com/julianolf/neovim`
3. `cd neovim`
    - If you want the **stable release**, also run `git checkout stable`.
4. `zig build -Doptimize=fast`
    - Run it without installing: `VIMRUNTIME=runtime ./zig-out/bin/nvim`
5. `zig build install -Doptimize=fast --prefix ~/.local`
    - The install is relocatable: `nvim` finds its runtime relative to the binary. See also [INSTALL.md](./INSTALL.md#install-from-source).

**Notes**:
- Zig downloads and builds all dependencies (libuv, LuaJIT, tree-sitter, …) and caches them in the Zig global cache.
- Build results are cached in `.zig-cache/`; rebuilds only compile what changed. To start over, `rm -rf .zig-cache zig-out`.
- `zig build -h` lists every step (`nvim_bin`, `install`, tests, lint, docs) and option.

## Running tests

- `zig build functionaltest` runs all functional tests.
- `zig build functionaltest -- test/functional/autocmd/bufenter_spec.lua` runs the tests in one file.
- `zig build unittest` runs the unit tests (LuaJIT builds only) and the Zig tests.

See [test/README.md](https://github.com/julianolf/neovim/blob/main/test/README.md) for the environment variables the tests use.

## Building

The `-Doptimize` mode sets the compiler optimizations and safety checks:

- `debug` (default): safety checks and full debug information, few optimizations. Use this for development.
- `safe`: optimized, keeps safety checks and debug information. Used for nightly releases.
- `fast`: fully optimized, no safety checks. Used for stable releases; packagers should use it.
- `small`: optimized for size.

Check the mode of a build with:

```bash
./zig-out/bin/nvim --version | grep ^Build
```

Install to a custom location with `--prefix` (or `-p`):

```bash
zig build install -Doptimize=fast --prefix $HOME/local/nvim
```

Packagers whose files are moved after the install (e.g. staged, then copied to `/usr`) can set the compiled-in install path with `-Dinstall-path=/usr`.

### PUC Lua

To build with "PUC Lua" 5.1 instead of LuaJIT:

```bash
zig build -Dluajit=false
```

### Build without unibilium

Unibilium is the only dependency which is licensed under LGPLv3 (there are no
GPLv3-only dependencies). This library is used for loading the terminfo database at
runtime, and can be disabled if the internal definitions for common terminals
are good enough:

```bash
zig build -Dunibilium=false
```

To confirm at runtime that unibilium was not included, check `has('terminfo') == 0`.

### Sanitizers

`-Dsanitize=undefined` (UBSan, already on in `debug` builds) or `-Dsanitize=thread` (TSan).

### Static binary (Linux)

Build for a musl target; the result is statically linked and runs on any Linux distribution:

```bash
zig build -Doptimize=fast -Dtarget=x86_64-linux-musl
```

### Using system dependencies

By default every dependency is bundled and linked statically. `zig build -h` lists the "System Integrations"; enabling one, e.g. `zig build -fsys=utf8proc`, uses the system's installation of that library (found with `pkg-config`). The integrations are `lua`, `uv` (libuv), `luv`, `unibilium`, `utf8proc`, `tree-sitter` and `libghostty`.

For example, with the Debian/Ubuntu packages `libluajit-5.1-dev libuv1-dev libunibilium-dev`:

```bash
zig build -fsys=lua -fsys=uv -fsys=unibilium
```

Debian's `lua-luv-dev` is built against PUC Lua, so keep luv bundled there when using LuaJIT.

`zig build --system deps_dir` enables all integrations and turns off dependency fetching. This requires you to pre-download the dependencies which don't have a system integration into `deps_dir` (at the time of writing these are ziglua, uncrustify and the built-in tree-sitter parsers, plus their own dependencies). You have to create subdirectories whose names are the respective package's hash under `deps_dir` and unpack the dependencies inside that directory - ziglua should go under `deps_dir/zlua-0.1.0-hGRpC1yrBQD9E43yOh9oeuNDrmg2hQwCD_3GmJdI1bCn` and so on. Hashes should be taken from `build.zig.zon`, and from the `build.zig.zon` of each package for its own dependencies. Use an empty zig global cache (e.g. set `ZIG_GLOBAL_CACHE_DIR`): zig 0.17.1 crashes if it holds a lazy dependency that is missing from `deps_dir`.

See the `prepare` function of [this `PKGBUILD`](https://git.sr.ht/~chinmay/nvim_build/tree/26364a4cf9b4819f52a3e785fa5a43285fb9cea2/item/PKGBUILD#L90) for an example.

If tree-sitter parsers are not bundled, they need to be available in a `parser/` runtime directory (e.g. `/usr/share/nvim/runtime/parser/`).

### Build offline

On a machine with network access, run `zig build --fetch=all`: it downloads every dependency into the Zig global cache (`zig env` shows where). Copy that directory to the isolated machine, point `ZIG_GLOBAL_CACHE_DIR` at it, and build as usual.

## Cross-compiling

Cross-compilation is often enabled by just setting `-Dtarget`, e.g. from a Linux host:

```bash
zig build -Dtarget=aarch64-macos
```

This automatically compiles a host Lua for use during the build. The
`-Dhost={target_string}` option can be used to override the platform for
running binaries during compile-time. Use `-Dhost=native` to force
cross-compiling or `-Dhost=` (empty string) to assume that target binaries
can run on the host during the build process (e.g. if target is x86 on a
x86_64 system, or if emulation is set up with binfmt or similar).

On a Mac, building for the other architecture (e.g. `-Dtarget=x86_64-macos.11.0`) also needs `--search-prefix "$(xcrun --show-sdk-path)/usr"`. Zig ships no libc headers for OpenBSD, so build OpenBSD natively.

### WebAssembly (experimental)

Neovim can be cross-compiled to WebAssembly using the `wasm32-emscripten` target.

- Requires the [Emscripten SDK](https://emscripten.org/docs/getting_started/downloads.html) (`emsdk`).
- After installing and activating it, pass its sysroot to `-Demscripten-sysroot`, e.g. `$EMSDK/upstream/emscripten/cache/sysroot`.

To build the WebAssembly target:

```bash
zig build nvim_bin \
  -Dtarget=wasm32-emscripten \
  -Demscripten-sysroot=$EMSDK/upstream/emscripten/cache/sysroot
```

This currently produces:

- `nvim.wasm`, the WebAssembly module.
- `nvim.js`, the JavaScript loader generated by Emscripten.

## Development tools

- `zig build compile_commands` writes `compile_commands.json` for clangd.
- `zig build lint` and `zig build format` run the linters and formatters; `zig build doc` regenerates the generated docs.
- To see the chain of includes of a file, run clang with the `-H` option and the include paths from `compile_commands.json`.

## Build prerequisites

- [Zig 0.17.1](https://ziglang.org/download/), the `minimum_zig_version` of `build.zig.zon`. It includes the C compiler and libc for every target, so no other compiler is needed. Distribution packages of Zig often lag behind; use the tarball from ziglang.org if yours is not 0.17.1.
- Git, to fetch the source (the version string uses `git describe` when available).

Platform-specific requirements:

### Linux and FreeBSD

Nothing else.

### macOS

Install the Xcode Command Line Tools (`xcode-select --install`): Zig uses the macOS SDK from them.

### Windows

Install [Visual Studio](https://visualstudio.microsoft.com/downloads/) or its Build Tools with the _Desktop development with C++_ workload: the bundled libghostty-vt uses the MSVC ABI. Then, from any shell:

```powershell
zig build -Doptimize=fast
zig build install -Doptimize=fast --prefix C:\nvim
```

The install has `bin\nvim.exe` plus `tee.exe`, `xxd.exe` and `win32yank.exe` (clipboard).

### OpenBSD

iconv comes from the `libiconv` package, under `/usr/local`:

```bash
doas pkg_add libiconv git
zig build --search-prefix /usr/local
```

### NixOS / Nix

A flake for Neovim is hosted at [nix-community/neovim-nightly-overlay](https://github.com/nix-community/neovim-nightly-overlay/).
