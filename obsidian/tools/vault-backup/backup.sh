#!/bin/bash
# Nightly mirror of the Svalbard vault into the Proton Drive sync folder.
#
# Backups/Svalbard is always the current state of the vault: new and changed
# files are copied, files the vault no longer has are removed. No history is
# kept here; note history comes from the sync server's snapshots.
#
# Backups/Svalbard-sync-log.md records what each run changed, because folder
# timestamps cannot answer "what actually updated last night". It lives beside
# the mirror rather than inside it: anything inside Svalbard/ that the vault
# does not have is removed by --delete on the next run.
#
# Excluded: .obsidian/ (plugins and the sync token; restored from dotfiles and
# the plugin store) and .trash/.
#
# Run by launchd (com.nate.vault-backup) at 03:30; run by hand any time:
#   ~/dotfiles/obsidian/tools/vault-backup/backup.sh
set -euo pipefail

SRC="${VAULT_SRC:-$HOME/Vaults/Svalbard}"
ROOT="${VAULT_BACKUP_ROOT:-$HOME/Library/CloudStorage/ProtonDrive-nate@nate.green-folder/Backups}"
DST="$ROOT/Svalbard"
LOG="${VAULT_BACKUP_LOG:-$HOME/Library/Logs/vault-backup.log}"
# The change log is written locally and then copied to Proton. Reading a file
# back off the Proton volume is not dependable: the 2026-09-25 03:30 run found
# Svalbard-sync-log.md unreadable (evicted, materialised on demand) and, being
# a read-modify-write under set -e, that failed the whole backup. Proton is now
# only ever written to.
CHANGES_LOG="${VAULT_BACKUP_CHANGES_LOG:-$HOME/Library/Logs/vault-backup-changes.md}"
SYNC_LOG="${VAULT_BACKUP_SYNC_LOG:-$ROOT/Svalbard-sync-log.md}"
# Runs kept in the Proton-side log, and files listed per run before it
# summarises the rest. A first sync or a big import should not bury the
# entries around it.
KEEP_RUNS="${VAULT_BACKUP_KEEP_RUNS:-60}"
MAX_LISTED="${VAULT_BACKUP_MAX_LISTED:-200}"

mkdir -p "$(dirname "$LOG")"
exec >>"$LOG" 2>&1
echo "== $(date '+%F %T') start"

[ -d "$SRC/Notes" ] || { echo "!! source has no Notes folder, refusing: $SRC"; exit 1; }
[ -d "$ROOT" ] || { echo "!! backup root missing (Proton Drive not mounted?): $ROOT"; exit 1; }
mkdir -p "$DST"

changes="$(mktemp)"
entry="$(mktemp)"
trap 'rm -f "$changes" "$entry"' EXIT

# --itemize-changes names every path rsync touches, on stdout, while errors
# stay on stderr and land in $LOG. A failing run still gets an entry: a silent
# failure is the thing this log exists to prevent (2026-09-24 died on an mmap
# deadlock and nothing surfaced it until someone read the log by hand).
# --whole-file is the fix for "mmap: Resource deadlock avoided", which failed
# every run from 2026-09-29 to 10-03 and intermittently before that. Without
# it rsync reads the destination file as a delta basis, and mmap on a Proton
# file whose local copy has been evicted returns EDEADLK. The giveaway was
# "cached on disk" falling from 3.0G to 16K as Proton reclaimed space. Copying
# whole files never opens the destination, and for a local-to-cloud mirror the
# delta algorithm buys nothing anyway.
status=0
rsync -a --whole-file --itemize-changes --delete \
	--exclude '.obsidian/' --exclude '.trash/' --exclude '.DS_Store' \
	"$SRC/" "$DST/" >"$changes" || status=$?

started="$(date '+%F %H:%M')"
{
	# Itemized codes: ">f+++++++++" is a new file, any other ">f" is an update,
	# "*deleting" is a removal. Directory and metadata-only lines are noise here.
	awk -v max="$MAX_LISTED" -v when="$started" -v status="$status" '
		# n must start numeric: an uninitialised awk variable subscripts as ""
		# while n++ subscripts as 0, which silently drops the first label.
		BEGIN { n = 0 }
		function record(action, file) { act[n] = action; path[n] = file; n++ }
		/^\*deleting / { sub(/^\*deleting +/, ""); record("deleted", $0); deleted++; next }
		/^>f/ {
			# Itemized code length is rsync-version dependent: 9 characters on
			# the rsync macOS ships, 11 on rsync 3.x. All pluses after ">f"
			# means a new file, whatever the width.
			code = $1
			$1 = ""
			sub(/^ /, "")
			if (substr(code, 3) ~ /^\++$/) { record("added", $0); added++ }
			else                            { record("updated", $0); updated++ }
			next
		}
		END {
			total = added + updated + deleted
			if (status != 0)
				printf "## %s — FAILED (rsync exit %s), %d file(s) copied before it stopped\n\n", when, status, total
			else if (total == 0)
				printf "## %s — no changes\n\n", when
			else
				printf "## %s — %d changed (%d updated, %d added, %d deleted)\n\n", \
					when, total, updated + 0, added + 0, deleted + 0
			shown = (n < max) ? n : max
			for (i = 0; i < shown; i++) printf "- %-8s %s\n", act[i], path[i]
			if (n > shown) printf "- ...and %d more\n", n - shown
			if (status != 0) print "\nSee ~/Library/Logs/vault-backup.log for the error."
			if (n > 0 || status != 0) print ""
		}
	' "$changes"
} >"$entry"

# Newest run first, assembled on local disk. Any previous header is dropped and
# rewritten, and entries past KEEP_RUNS fall off the end. The mirror is what
# matters, so nothing in here may fail the run: a lost log entry is a nuisance,
# a skipped backup is not.
write_change_log() {
	mkdir -p "$(dirname "$CHANGES_LOG")"
	# One-time seed from the Proton copy, for logs written before this was
	# local. Best-effort by design.
	if [ ! -f "$CHANGES_LOG" ] && [ -f "$SYNC_LOG" ]; then
		cp "$SYNC_LOG" "$CHANGES_LOG" 2>/dev/null || :
	fi
	{
		echo "# Svalbard backup — what changed each night"
		echo
		echo "Mirror of the vault at Backups/Svalbard, written by dotfiles"
		echo "obsidian/tools/vault-backup/backup.sh. Newest run first."
		echo
		cat "$entry"
		if [ -f "$CHANGES_LOG" ]; then
			awk -v keep="$((KEEP_RUNS - 1))" '
				/^## / { found = 1; runs++ }
				found && runs > keep { exit }
				found
			' "$CHANGES_LOG"
		fi
	} >"$CHANGES_LOG.tmp"
	mv "$CHANGES_LOG.tmp" "$CHANGES_LOG"
	publish_change_log
}

# Copy the local log onto the Proton volume via a temp file and a rename.
#
# A plain `cp` over the existing file fails at 03:30 with "Operation not
# permitted" (2026-09-26 and 09-27), while rsync writing into Svalbard/ in the
# same run succeeds. rsync writes a temp file and renames; cp truncates the
# existing file in place, which the File Provider refuses when it is asleep or
# the file is evicted. So write a fresh file and rename over the target, which
# never opens the old one. A failure is not lost work: the local log is
# authoritative and the next successful run publishes every entry since.
publish_change_log() {
	if cp "$CHANGES_LOG" "$SYNC_LOG.tmp" 2>/dev/null \
		&& mv -f "$SYNC_LOG.tmp" "$SYNC_LOG" 2>/dev/null; then
		return 0
	fi
	rm -f "$SYNC_LOG.tmp" 2>/dev/null || :
	# Last resort: remove the target first, so cp creates rather than truncates.
	rm -f "$SYNC_LOG" 2>/dev/null || :
	cp "$CHANGES_LOG" "$SYNC_LOG"
}
if write_change_log; then
	echo "   sync log: $SYNC_LOG"
else
	echo "!! could not update the change log (backup itself unaffected): $SYNC_LOG"
fi

# Logical size, not du: Proton evicts local copies of synced files, so du
# reports only what is still cached and reads like a half-finished backup.
# 2026-09-24 showed 3.0G on disk for 9.3G of content, all of it present.
content="$(find "$DST" -type f -exec stat -f%z {} + | awk '
	{ total += $1 }
	END {
		if (total >= 1000000000) printf "%.1f GB", total / 1000000000
		else                     printf "%.1f MB", total / 1000000
	}')"
echo "   files in copy: $(find "$DST" -type f | wc -l | tr -d ' ')  content: ${content}  cached on disk: $(du -sh "$DST" | cut -f1)"
if [ "$status" -ne 0 ]; then
	echo "!! $(date '+%F %T') rsync exited $status — backup is incomplete"
	exit "$status"
fi
echo "== $(date '+%F %T') done"
