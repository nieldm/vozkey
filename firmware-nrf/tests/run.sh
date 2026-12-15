#!/bin/sh
# Host unit tests for the pure C modules. Usage: firmware-nrf/tests/run.sh
set -e
cd "$(dirname "$0")"
out=$(mktemp -d)
for t in test_*.c; do
	name=${t%.c}
	cc -std=c11 -Wall -Wextra -Werror -fsanitize=address,undefined -g "$t" ../src/${name#test_}.c -o "$out/$name"
	"$out/$name"
done
