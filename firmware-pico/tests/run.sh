#!/bin/sh
# Host unit tests for the UART frame codec.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cc -std=c11 -Wall -Wextra -Werror -fsanitize=address,undefined -g \
  "$here/test_frame.c" "$here/../src/frame.c" -o "$out/test_frame"
"$out/test_frame"
