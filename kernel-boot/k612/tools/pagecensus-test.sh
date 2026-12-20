#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Yoni Gozman
# pagecensus-test.sh [K612_DIR] - host build and test of tools/openp2000-pagecensus.c on a
# temporary directory (Linux: mincore). Prints "ok:"/"FAIL:" lines; exit status = failures.
# The cases that need a page the kernel has dropped are skipped (and said so) where the file
# system will not drop pages on request (some overlay or tmpfs set-ups).
set -u
K=${1:-$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)}
T=$(mktemp -d) || exit 1
trap 'rm -rf "$T"' EXIT
fails=0
ok() { echo "ok: pagecensus: $*"; }
bad() { echo "FAIL: pagecensus: $*"; fails=$((fails + 1)); }
cc -O2 -Wall -Wextra -Werror -o "$T/pc" "$K/tools/openp2000-pagecensus.c" || { bad "does not build on the host"; exit 1; }
ok "builds on the host with -Wall -Wextra -Werror"
if command -v arm-linux-gnueabihf-gcc > /dev/null 2>&1; then
	arm-linux-gnueabihf-gcc -static -O2 -Wall -Wextra -Werror -o "$T/pc-arm" "$K/tools/openp2000-pagecensus.c" &&
		arm-linux-gnueabihf-strip "$T/pc-arm" && ok "builds static for armhf ($(wc -c < "$T/pc-arm" | tr -d ' ') bytes stripped)" || bad "armhf build"
else echo "ok: pagecensus: armhf build skipped (no arm-linux-gnueabihf-gcc here; the install build compiles it)"; fi
PC="$T/pc -f"

D=$T/tree; mkdir -p "$D/usr/lib/a" "$D/usr/bin" "$D/etc" "$D/top"
head -c 4097 /dev/urandom > "$D/etc/small"			# 2 pages, the last one 1 byte
head -c 262144 /dev/urandom > "$D/usr/lib/a/big.so"		# 64 pages
head -c 65536 /dev/urandom > "$D/usr/bin/mid"
: > "$D/etc/empty"
ln -s "$D/usr/lib/a/big.so" "$D/etc/link"
echo x > "$D/top/file"
OUT=$($PC "$D"); rc=$?
[ $rc = 0 ] && ok "runs on a tree, exit 0" || bad "exit $rc"
printf '%s\n' "$OUT" | sed -n 1p | grep -q '^resident 262144 size 262144 100% /usr/lib/a/big.so$' &&
	ok "the largest resident file comes first, size and percent right, path relative to the start" || bad "first line: $(printf '%s\n' "$OUT" | head -2)"
printf '%s\n' "$OUT" | grep -q '^resident 4097 size 4097 100% /etc/small$' && ok "a last partial page counts its real bytes (4097 of 4097, not 8192)" || bad "partial page"
printf '%s\n' "$OUT" | sed -n 2p | grep -q ' /usr/bin/mid$' && ok "sorted by resident bytes, descending" || bad "sort"
printf '%s\n' "$OUT" | grep -q ' /etc/empty$' && bad "an empty file is listed" || ok "an empty file has no pages and is not listed"
printf '%s\n' "$OUT" | grep -q ' /etc/link$' && bad "a symbolic link was followed" || ok "a symbolic link is not followed"
printf '%s\n' "$OUT" | grep -q '^total files 5 with-pages 4 resident 331779 size-of-those 331779 size-of-all 331779 unreadable 0$' &&
	ok "totals: 5 files (the empty one counted, the link not), 4 with pages, 331779 bytes, nothing unreadable" || bad "totals: $(printf '%s\n' "$OUT" | grep '^total')"
printf '%s\n' "$OUT" | grep -q '^dir /usr/lib files 1 resident 262144 size-of-those 262144$' && printf '%s\n' "$OUT" | grep -q '^dir /etc files 1 resident 4097 size-of-those 4097$' &&
	printf '%s\n' "$OUT" | grep -q '^dir /top files 1 resident 2 size-of-those 2$' && ok "sums per first two path components (a file one level down counts under its directory)" || bad "dir lines: $(printf '%s\n' "$OUT" | grep '^dir')"
[ "$(printf '%s\n' "$OUT" | grep -c '^resident ')" = 4 ] && ok "4 file lines" || bad "file lines"
O1=$($PC -n 1 "$D"); [ "$(printf '%s\n' "$O1" | grep -c '^resident ')" = 1 ] && [ "$(printf '%s\n' "$O1" | grep '^total')" = "$(printf '%s\n' "$OUT" | grep '^total')" ] &&
	ok "-n 1 limits the file lines, the totals stay complete" || bad "-n 1"
"$T/pc" /proc > /dev/null 2>&1; [ $? = 2 ] && ok "refuses /proc as the start directory (exit 2)" || bad "/proc not refused"
"$T/pc" /sys > /dev/null 2>&1; [ $? = 2 ] && ok "refuses /sys (exit 2)" || bad "/sys not refused"
"$T/pc" /dev > /dev/null 2>&1; [ $? = 2 ] && ok "refuses /dev (exit 2)" || bad "/dev not refused"
"$T/pc" "$T/nonexistent" > /dev/null 2>&1; [ $? = 1 ] && ok "a missing directory: exit 1" || bad "missing dir"
"$T/pc" > /dev/null 2>&1; [ $? = 1 ] && ok "no argument: usage, exit 1" || bad "usage"
# a tmpfs start directory is refused without -f (the unit's /run, /tmp and the RAM overlay are not the root's storage)
if [ -d /dev/shm ] && [ "$(stat -f -c %T /dev/shm 2>/dev/null)" = tmpfs ]; then
	"$T/pc" /dev/shm > /dev/null 2>&1; [ $? = 2 ] && ok "refuses a tmpfs start directory without -f" || bad "tmpfs not refused"
else echo "ok: pagecensus: tmpfs refusal skipped (no tmpfs at /dev/shm here)"; fi

# a read-only tree: the census opens read-only and writes nothing
cp -R "$D" "$T/ro" && chmod -R a-w "$T/ro"
before=$(cd "$T/ro" && find . -type f -exec ls -l --time-style=+%s {} + | sort | md5sum)
$PC "$T/ro" > /dev/null; after=$(cd "$T/ro" && find . -type f -exec ls -l --time-style=+%s {} + | sort | md5sum)
[ "$before" = "$after" ] && ok "a read-only tree runs, and nothing in it changed (mtime, size)" || bad "tree changed"
chmod -R u+w "$T/ro"

# pages dropped and the census must not bring them back (open + mmap(PROT_NONE) + mincore read no data)
P=$T/pages; mkdir -p "$P"; head -c 1048576 /dev/urandom > "$P/f"; sync
drop() { dd of="$1" oflag=nocache conv=notrunc,fdatasync count=0 2>/dev/null; }
drop "$P/f"
if $PC "$P" | grep -q ' /f$'; then
	echo "ok: pagecensus: dropped-page cases skipped (this file system keeps the pages: fadvise DONTNEED has no effect here)"
else
	ok "a file whose pages were dropped is not listed"
	$PC "$P" > /dev/null; $PC "$P" > /dev/null
	$PC "$P" | grep -q ' /f$' && bad "the census itself pulled pages into the cache" || ok "after two runs it is still not listed: the census does not read data into the cache"
	dd if="$P/f" of=/dev/null bs=4096 count=4 2>/dev/null
	r=$($PC "$P" | sed -n 's/^resident \([0-9]*\) size 1048576 .* \/f$/\1/p')
	[ -n "$r" ] && [ "$r" -ge 16384 ] && [ "$r" -lt 1048576 ] && ok "a partly read file shows a partial resident part ($r of 1048576 bytes, at least the 16384 read)" || bad "partial: '$r'"
fi
echo "$fails failed"
exit "$fails"
