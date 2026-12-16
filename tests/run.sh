#!/usr/bin/env bash
# Runs every suite, or the ones named: tests/run.sh [guards|local-org|mlocal|golden-rule|demo-kit|tools|data-loader|refs|lint ...]
# No suite contacts an org. Runs under macOS /bin/bash 3.2, the bash the hooks and tools get.
set -u
cd "$(dirname "$0")/.." || exit 1
for p in jq node python3 perl shellcheck; do command -v $p >/dev/null || { echo "tests need $p" >&2; exit 2; }; done

lint() {
  local f rc=0 scripts=()
  while IFS= read -r f; do scripts+=("$f"); done < <(grep -rlE '^#!.*bash|^# shellcheck shell=bash' erp-sf tests --exclude='*.md' | sort)
  for f in "${scripts[@]}"; do /bin/bash -n "$f" || rc=1; done
  # excluded: known and harmless, see CLAUDE.md
  shellcheck -S warning -e SC2164,SC2046,SC2043,SC2034 "${scripts[@]}" || rc=1
  while IFS= read -r f; do
    case "$f" in
      *.mjs)  node --check "$f" ;;
      *.pl)   perl -wc "$f" 2>&1 | grep -v 'syntax OK$'; [ "${PIPESTATUS[0]}" = 0 ] ;;
      *.py)   python3 -c 'import ast,sys; ast.parse(open(sys.argv[1]).read())' "$f" ;;
      *.json) jq empty "$f" ;;
    esac || rc=1
  done < <(find .claude-plugin erp-sf tests -type f)
  [ $rc = 0 ] && echo "lint: ${#scripts[@]} shell scripts ok"
  return $rc
}

failed=""
[ $# -gt 0 ] || set -- lint refs guards local-org mlocal golden-rule demo-kit tools data-loader
for s in "$@"; do
  case "$s" in
    lint) lint ;;
    refs) python3 tests/check_refs.py ;;
    data-loader) python3 tests/test_data_loader.py ;;
    guards|local-org|mlocal|golden-rule|demo-kit|tools) /bin/bash "tests/$s.sh" ;;
    *) echo "no suite '$s'" >&2; false ;;
  esac || failed="$failed $s"
done
[ -z "$failed" ] && echo "All suites passed" && exit 0
echo "FAILED:$failed"; exit 1
