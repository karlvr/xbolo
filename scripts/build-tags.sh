# Functions for the version and the build number of XBolo. Source this file in
# a script that sets ROOT to the repository root.
#
# A release tag `releases/<version>`, such as releases/1.0 or releases/1.0.1,
# gives the version (CFBundleShortVersionString). A person makes this tag. The
# version of a build is the highest release tag that HEAD contains. A tag with
# no dot in its version, such as releases/202305, does not count.
#
# A build tag `builds/<number>` marks the commit of a notarized release, and
# gives the build number (CFBundleVersion). When HEAD has a build tag, a build
# uses its number again. Otherwise it uses one more than the highest build tag.
# So a build number identifies one commit, and each new release has a higher
# number. A build tag is annotated, with the message `XBolo <version>
# (<number>)`.

# The build number when there is no build tag. The release of releases/202305
# has the build number 1978, so the numbers continue after it.
FIRST_BUILD_NUMBER=1979

# Stops the script when the working tree has changes, because a build tag
# must mark the code of the build.
require_clean_tree() {
  if [[ -n "$(git -C "$ROOT" status --porcelain)" ]]; then
    echo "error: the working tree has changes. Commit them, so that the build tag marks the code of the build." >&2
    exit 1
  fi
}

# Sets VERSION to the version of the highest release tag that HEAD contains,
# or to the empty string when HEAD contains no release tag. Call it in the
# script's own shell, not in a subshell.
choose_version() {
  # awk reads all the lines, because an early exit would break the pipe.
  VERSION="$(git -C "$ROOT" tag --merged HEAD --list 'releases/*' --sort=-version:refname |
    sed -nE 's#^releases/([0-9]+(\.[0-9]+){1,2})$#\1#p' | awk 'NR == 1')"
}

# Prints the numbers of the build tags that `git tag --list` gives with the
# options $@, one on each line. Tags with other names give nothing.
build_tag_numbers() {
  git -C "$ROOT" tag --list "$@" 'builds/*' | sed -n 's#^builds/\([0-9][0-9]*\)$#\1#p'
}

# Sets BUILD_NUMBER to the build number of a build at HEAD. Call it in the
# script's own shell, not in a subshell. Stops the script when HEAD has more
# than one build tag.
choose_build_number() {
  local head highest
  head="$(build_tag_numbers --points-at HEAD | sort -un)"
  if [[ "$head" == *$'\n'* ]]; then
    echo "error: HEAD has more than one build tag: $(echo $head)." >&2
    exit 1
  fi
  if [[ -n "$head" ]]; then
    BUILD_NUMBER="$head"
    echo "HEAD is build $BUILD_NUMBER, so the build uses that number again."
    return
  fi
  highest="$(build_tag_numbers | sort -n | tail -n 1)"
  BUILD_NUMBER=$((${highest:-$((FIRST_BUILD_NUMBER - 1))} + 1))
  echo "HEAD has no build tag, so the build uses the new build number $BUILD_NUMBER."
}

# Tags HEAD as build $1 of the version $2. Does not tag again when HEAD has the
# tag already. Stops the script when the tag marks a different commit. Does not
# push the tag.
tag_build() {
  local tag="builds/$1"
  if git -C "$ROOT" rev-parse --quiet --verify "refs/tags/$tag" >/dev/null; then
    if [[ "$(git -C "$ROOT" rev-parse "$tag^{commit}")" != "$(git -C "$ROOT" rev-parse HEAD)" ]]; then
      echo "error: $tag marks a different commit, so HEAD cannot have it." >&2
      exit 1
    fi
  else
    git -C "$ROOT" tag --annotate "$tag" --message "XBolo $2 ($1)"
    echo "Tagged HEAD as $tag."
  fi
}
