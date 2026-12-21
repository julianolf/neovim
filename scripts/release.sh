#!/usr/bin/env bash

# Usage:
#   ./scripts/release.sh
#   ./scripts/release.sh --use-current-commit
#   ./scripts/release.sh --only-bump
#
# Performs steps to tag a release.
#
# Steps:
#   Create the "release" commit:
#     - build.zig.zon: Drop the "-dev" prerelease from .version
#     - build.zig: Unset api_prerelease
#     - Create test/functional/fixtures/api_level_N.mpack
#     - Add date and version to runtime/org.neovim.nvim.appdata.xml
#     - Tag the commit.
#   Create the "version bump" commit:
#     - build.zig.zon: Set .version to the next "-dev" version

set -e
set -u
set -o pipefail

ARG1=${1:-no}

__sed=$( [ "$(uname)" = Darwin ] && echo 'sed -E' || echo 'sed -r' )

cd "$(git rev-parse --show-toplevel)"

__DATE=$(date +'%Y-%m-%d')
__LAST_TAG=$(git describe --abbrev=0)
[ -z "$__LAST_TAG" ] && { echo 'ERROR: no tag found'; exit 1; }
__ZON_VERSION=$(grep -E '^ *\.version = "' build.zig.zon)
__VERSION_MAJOR=$(echo "$__ZON_VERSION" | $__sed 's/.*"([[:digit:]]+)\.[[:digit:]]+\.[[:digit:]]+.*/\1/')
__VERSION_MINOR=$(echo "$__ZON_VERSION" | $__sed 's/.*"[[:digit:]]+\.([[:digit:]]+)\.[[:digit:]]+.*/\1/')
__VERSION_PATCH=$(echo "$__ZON_VERSION" | $__sed 's/.*"[[:digit:]]+\.[[:digit:]]+\.([[:digit:]]+).*/\1/')
__VERSION="${__VERSION_MAJOR}.${__VERSION_MINOR}.${__VERSION_PATCH}"
__API_LEVEL=$(grep -E 'const api_level = ' build.zig\
  |$__sed 's/.*api_level = ([[:digit:]]+);.*/\1/')
{ [ -z "$__VERSION_MAJOR" ] || [ -z "$__VERSION_MINOR" ] || [ -z "$__VERSION_PATCH" ]; } \
  &&  { echo "ERROR: version parse failed: '${__VERSION}'"; exit 1; }
__RELEASE_MSG="NVIM v${__VERSION}

"
__BUMP_MSG="build: version bump"
__RELEASE_BRANCH="release-${__VERSION_MAJOR}.${__VERSION_MINOR}"

echo "Most recent tag: ${__LAST_TAG}"
echo "Release version: ${__VERSION}"

_git_log_pretty() {
  git cliff --config scripts/cliff.toml --unreleased || echo 'git cliff failed'
}

_do_release_commit() {
  $__sed -i.bk 's/^( *\.version = "[[:digit:]]+\.[[:digit:]]+\.[[:digit:]]+)-dev"/\1"/' build.zig.zon
  if grep 'const api_prerelease = true;' build.zig > /dev/null; then
    $__sed -i.bk 's/(const api_prerelease =) true;/\1 false;/' build.zig
    zig build
    zig-out/bin/nvim --api-info > "test/functional/fixtures/api_level_$__API_LEVEL.mpack"
    git add "test/functional/fixtures/api_level_${__API_LEVEL}.mpack"
    zig build doc
    git add -u -- runtime/doc/
  fi

  $__sed -i.bk 's,(<releases>),\1\
    <release date="'"${__DATE}"'" version="'"${__VERSION}"'"/>,' runtime/org.neovim.nvim.appdata.xml
  git add runtime/org.neovim.nvim.appdata.xml

  if ! test "$ARG1" = '--use-current-commit' ; then
    echo "Building changelog since ${__LAST_TAG}..."

    git add build.zig.zon build.zig
    (echo "${__RELEASE_MSG}"; _git_log_pretty) | git commit --edit -F -
  fi

  git tag --sign -a v"${__VERSION}" -m "NVIM v${__VERSION}"
}

_do_bump_commit() {
  $__sed -i.bk 's/^( *\.version = "[[:digit:]]+\.[[:digit:]]+\.)[[:digit:]]+"/\1?-dev"/' build.zig.zon
  rm -f build.zig.zon.bk build.zig.bk
  rm -f runtime/org.neovim.nvim.appdata.xml.bk
  nvim +'/\.version' +1new +'exe "norm! iUpdate version numbers!!!"' \
    -O build.zig.zon

  git add build.zig.zon
  git commit -m "$__BUMP_MSG"
}

_print_next_steps() {
  echo "
Next steps:
    - Run tests/CI (version_spec.lua)!
    - Push the tag:
        git push origin tag v${__VERSION}
    - Run the release workflow from the tag (--ref), else it builds master:
        gh workflow run release.yml -R julianolf/neovim --ref v${__VERSION} -f tag_name=v${__VERSION}"
  if [ "$__VERSION_PATCH" = 0 ]; then
    cat <<EOF
    - Create the ${__RELEASE_BRANCH} branch, with version ${__VERSION_MAJOR}.${__VERSION_MINOR}.1-dev:
        git checkout -b ${__RELEASE_BRANCH} v${__VERSION}
        sed -E -i.bk 's/^( *\.version = "${__VERSION_MAJOR}\.${__VERSION_MINOR}\.)0"/\11-dev"/' build.zig.zon && rm build.zig.zon.bk
        git commit -m '${__BUMP_MSG}' build.zig.zon
        git push origin ${__RELEASE_BRANCH}
        gh label create 'ci:backport ${__RELEASE_BRANCH}' -R julianolf/neovim
EOF
  fi
  echo "    - Update website: index.html"
}

if ! test "$ARG1" = '--only-bump' ; then
  _do_release_commit
fi
_do_bump_commit
_print_next_steps
