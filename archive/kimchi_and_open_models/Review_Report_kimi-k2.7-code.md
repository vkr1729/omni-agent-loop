I’ll start by getting a quick overview of the repository, then dive into security, logic, edge cases, and performance in parallel.I’ve reviewed the three main executable files in parallel. Now I’ll read the actual files to pull exact line numbers and verify the most critical findings before synthesizing the final report.I found numerous issues across the three executable files. Below is a severity-ranked review with concrete evidence and the assumptions that make each one a bug.

## Critical

**1. Shell injection in `build_and_test.sh` via `eval "$TEST_CMD"`**
- Evidence: `build_and_test.sh:390` — `if eval "$TEST_CMD" >> "$TEST_REPORT" 2>&1; then`
- Assumption: `TEST_CMD` is a simple, trusted command string.
- Why it’s wrong: `eval` re-parses the string, so `TEST_CMD="npm test; rm -rf /data"` executes arbitrary commands. Even `TEST_CMD` containing spaces breaks.

**2. Unquoted CLI variables in command position**
- Evidence: `build_and_test.sh:696` — `$REVIEW_CLI --model "$REVIEW_MODEL" ...`; `build_and_test.sh:892` — `$IMPL_CLI --model "$IMPL_MODEL" --yolo "/goal Execute"`
- Assumption: `--impl-cli` and `--review-cli` are always safe, single-word commands.
- Why it’s wrong: Passing `--impl-cli 'cmd; rm -rf'` executes the injected command. Spaces in paths also split.

**3. Predictable `/tmp` files enable symlink race**
- Evidence: `build_and_test.sh:591,595` — `/tmp/headroom_diff_$$`, `/tmp/headroom_test_$$`; `build_and_test.sh:643,685` — `/tmp/agy_prompt_$$`
- Assumption: `/tmp` is private and the PID is sufficient entropy.
- Why it’s wrong: On multi-user systems an attacker can pre-create symlinks at these paths, redirecting code diffs/test output to arbitrary files.

**4. `git add -N .` mutates the git index**
- Evidence: `build_and_test.sh:411` — `git add -N . 2>/dev/null || true`
- Assumption: Untracked files can be staged as intent-to-add without side effects.
- Why it’s wrong: This changes repo state, staging files the user deliberately left untracked; if interrupted, the index mutation persists.

## High

**5. Arbitrary file read/write in `orchestrator.py`**
- Evidence: `scripts/orchestrator.py:151` — `plan_path = os.environ.get("IMPL_PLAN", "implementation_plan.md")`; `scripts/orchestrator.py:164,209,291` — `sys.argv[2]` used directly as path.
- Assumption: `IMPL_PLAN` and arguments are always workspace-relative safe paths.
- Why it’s wrong: `IMPL_PLAN=/etc/passwd ./scripts/orchestrator.py check-active` reads arbitrary files; `inject-bugfix` writes to any path.

**6. Read–modify–write race on `implementation_plan.md`**
- Evidence: `scripts/orchestrator.py:222-246` and `267-275`
- Assumption: Only one process touches the plan at a time.
- Why it’s wrong: Concurrent runs read the same version, compute different new versions, and the last write clobbers the other.

**7. Regex corrupts unrelated inline code / status**
- Evidence: `scripts/orchestrator.py:234-237`
  ```python
  status_pattern = r'`[^`]*?(?:LOCKED|EXECUTING|BUGFIX PLANNED|EXECUTION COMPLETE|NOT STARTED)[^`]*`'
  new_plan = re.sub(status_pattern, new_status, new_plan, count=1)
  ```
- Assumption: The only place these words appear in backticks is the status badge.
- Why it’s wrong: Markdown like `` `git status` shows `EXECUTING` `` gets replaced with `` `🐛 BUGFIX PLANNED` ``.

**8. `check-no-bugs` treats any failure as “clean review”**
- Evidence: `build_and_test.sh:1051`
  ```bash
  if python3 scripts/orchestrator.py check-no-bugs "$PROJECT_DIR/.review_output.md"; then
      log_warn "Review found bugs — injecting bugfix plan..."
  else
      log_success "Clean review — no bugs found!"
  ```
- Assumption: A non-zero exit code means no bugs, not an error.
- Why it’s wrong: If `orchestrator.py` is missing, crashes, or the file is unreadable, the script reports a clean review.

**9. `curl | bash` remote installer**
- Evidence: `build_and_test.sh:285` — `curl -fsSL https://antigravity.google/cli/install.sh | bash`
- Assumption: The remote URL and TLS are trustworthy.
- Why it’s wrong: No checksum verification; a compromised or MITM’d URL executes arbitrary code.

**10. Unvalidated `PROJECT_DIR` and `TEMPLATE_DIR` in `antigravity-init.sh`**
- Evidence: `antigravity-init.sh:15-16` — `TEMPLATE_DIR="$HOME/.antigravity/templates"`; `PROJECT_DIR="$(pwd)"`
- Assumption: The user always runs the script from the intended project root.
- Why it’s wrong: Running from `/` initializes git in `/` and copies files into the root filesystem.

**11. Symlink attacks in `antigravity-init.sh`**
- Evidence: `antigravity-init.sh:64-65,138-143,158-256` — `cp` and `cat >` into `PROJECT_DIR` without checking for symlinks.
- Assumption: Target files are absent or regular files owned by the user.
- Why it’s wrong: A pre-existing symlink `GEMINI.md -> /etc/passwd` causes `cp` to overwrite `/etc/passwd`.

**12. Permission bypass flags combined with injectable variables**
- Evidence: `build_and_test.sh:871,878,885,892` — uses `--dangerously-skip-permissions`, `--permission-mode bypassPermissions`, `--yolo` with unquoted/allowlist-free `$IMPL_CLI`/`$IMPL_MODEL`.
- Assumption: The chosen CLI/model is trusted and the only way to inject code is via those variables.
- Why it’s wrong: With bypass flags enabled, any injection into CLI or model strings becomes immediate arbitrary command execution.

## Medium

**13. `orchestrator.py` status regex is format-fragile**
- Evidence: `scripts/orchestrator.py:225`
  ```python
  bugfix_pattern = r'(##\s*🐛\s*Bugfix Plan\s*\n).*?(?=\n##\s|\n---\s*\n|$)'
  ```
- Assumption: Bugfix Plan is always exactly `## 🐛 Bugfix Plan` and the terminator is always `## ` or `---`.
- Why it’s wrong: `### Bugfix Plan` or `# 🐛 Bugfix Plan` causes append/duplicate sections.

**14. `extract-bugfix` terminator is broken**
- Evidence: `scripts/orchestrator.py:189`
  ```python
  match = re.search(r'(?i)(###?\s*(?:🐛\s*)?Bugfix Plan.*?)(?=###?\s*End of Bugfix Plan|(?:\n---)|\n##\s|$)', review_content, re.DOTALL)
  ```
- Assumption: `\n##\s` correctly terminates before any next heading.
- Why it’s wrong: `###` headings are not matched by `\n##\s`, so the regex can swallow far more content than intended.

**15. `content_type` and `model` are unvalidated**
- Evidence: `scripts/orchestrator.py:292-293,308`
  ```python
  content_type = sys.argv[3]
  model = sys.argv[4] if len(sys.argv) >= 5 else "claude-opus"
  res = headroom.compress(messages, model=model, compress_user_messages=True)
  ```
- Assumption: These are always sensible values.
- Why it’s wrong: `model` can contain newlines/control characters or select an expensive model; `content_type` is ignored entirely, indicating an API mismatch.

**16. Unbounded file reads**
- Evidence: `scripts/orchestrator.py:155,167,211,222,268,297` — `f.read()` with no size cap.
- Assumption: Files are reasonable size.
- Why it’s wrong: A multi-GB file or FIFO causes OOM or indefinite blocking.

**17. SQLite cache grows without bound**
- Evidence: `scripts/orchestrator.py:21-145` — inserts with `hash TEXT PRIMARY KEY`, no TTL enforcement or eviction.
- Assumption: Compression cache size is negligible.
- Why it’s wrong: Long-term use can fill the disk.

**18. `archive-plan` scatters history across directories**
- Evidence: `scripts/orchestrator.py:253-255`
  ```python
  history_path = os.path.join(os.path.dirname(plan_path) or ".", "execution_history.md")
  ```
- Assumption: `plan_path` is always in the project root.
- Why it’s wrong: An absolute or relative plan path writes history to an unexpected directory.

**19. `mark-bugfix-complete` regex is brittle**
- Evidence: `scripts/orchestrator.py:269-272`
  ```python
  new_content, count = re.subn(r'(🐛\s*BUGFIX PLANNED|💻\s*EXECUTING)', r'✅ EXECUTION COMPLETE', content, count=1)
  ```
- Assumption: Status emoji and text are separated by exactly one space.
- Why it’s wrong: `🐛BUGFIX PLANNED` (no space) is not matched, causing a false error.

**20. `check-no-bugs` matches “Bugfix Plan” anywhere**
- Evidence: `scripts/orchestrator.py:169`
  ```python
  bugfix_section = re.search(r'(?i)(?:🐛\s*)?Bugfix Plan(.*?)(?:End of Bugfix Plan|$)', content, re.DOTALL)
  ```
- Assumption: “Bugfix Plan” only appears as a heading.
- Why it’s wrong: A sentence like “This is not a Bugfix Plan” triggers the parser.

**21. Incomplete cleanup in `build_and_test.sh`**
- Evidence: `build_and_test.sh:154-157` — `cleanup` removes `agy_prompt` but not `/tmp/headroom_diff_$$` or `/tmp/headroom_test_$$`.
- Assumption: Only the agy prompt is sensitive.
- Why it’s wrong: Compressed diffs and test reports may remain in `/tmp`.

**22. Trap only catches `EXIT`**
- Evidence: `build_and_test.sh:957` — `trap cleanup EXIT`
- Assumption: `EXIT` always fires on Ctrl-C.
- Why it’s wrong: During long subprocess calls, `INT`/`TERM` may kill the subprocess without running the trap.

**23. `antigravity-init.sh` uses `grep` with unescaped regex**
- Evidence: `antigravity-init.sh:100-101` — `if ! grep -q "^${entry}$" "$PROJECT_DIR/.gitignore"`
- Assumption: `.gitignore` entries are literal strings.
- Why it’s wrong: Entries like `REVIEW_PROMPT_TEMPLATE.md` treat `.` as a wildcard, so duplicates can be appended.

**24. Update mode overwrites rule files without backup**
- Evidence: `antigravity-init.sh:64-75`
- Assumption: Local edits to rule files should always be discarded.
- Why it’s wrong: Users may have customized `CLAUDE.md` etc.; update mode destroys those edits.

**25. Version stamping appends repeatedly**
- Evidence: `antigravity-init.sh:82-90`
- Assumption: Each update should add a new version comment.
- Why it’s wrong: Running `--update` multiple times bloats files with duplicate comments.

**26. No preflight for `python3` / `scripts/orchestrator.py`**
- Evidence: `build_and_test.sh:241-266` — checks only `git` and `$IMPL_CLI`.
- Assumption: `python3` and the orchestrator script are always present.
- Why it’s wrong: The script fails late, after it has already mutated state.

**27. `compress` falls back to raw content silently**
- Evidence: `scripts/orchestrator.py:303-306`
  ```python
  except ImportError:
      print(file_content)
      sys.exit(0)
  ```
- Assumption: Compression is optional, so raw output is acceptable.
- Why it’s wrong: If compression is intended to reduce tokens or redact sensitive content, the fallback defeats that purpose.

**28. `agy_for_account` fails on zero args**
- Evidence: `build_and_test.sh:83-87`
  ```bash
  agy_for_account() {
      local acct_dir="$1"
      shift
  ```
- Assumption: The function is always called with at least one argument.
- Why it’s wrong: `set -e` causes the script to abort if called with zero args.

## Low / Performance

**29. `max_turns` parameter in `run_executor` is unused**
- Evidence: `build_and_test.sh:860` — `local max_turns="$1"` is never referenced.
- Assumption: The parameter is passed to the CLI.
- Why it’s wrong: Hardcoded CLI limits differ from the caller’s intent; misleading API.

**30. Executor calls have no timeout**
- Evidence: `build_and_test.sh:903-926` — `execute_fix` and `execute_initial_plan` call `run_executor` without `timeout`.
- Assumption: The underlying CLI always terminates.
- Why it’s wrong: A hung LLM call can block the script indefinitely.

**31. Prompts loaded via `$(cat ...)` can hit `ARG_MAX`**
- Evidence: `build_and_test.sh:694,696,719`
- Assumption: Prompts are small enough to fit on the command line.
- Why it’s wrong: Large diffs can exceed the system argument limit.

**32. `orchestrator.py` items() performs N+1 queries**
- Evidence: `scripts/orchestrator.py:137-144`
- Assumption: Cache is small.
- Why it’s wrong: Large caches cause unnecessary SQLite round trips.

**33. `build_and_test.sh` main loop semantics are confusing**
- Evidence: `build_and_test.sh:994-1039`
- Assumption: `MAX_FIX_ITERATIONS=2` means two fix attempts.
- Why it’s wrong: The loop runs `0..2`, attempting fixes in iterations 1 and 2, so iteration count labels are off-by-one.

## Summary

The most dangerous issues are shell injection, unquoted command variables, predictable temp files, and the intentional permission-bypass flags. Together they make `build_and_test.sh` execute arbitrary shell code when given untrusted CLI/model names or environment variables. `orchestrator.py` has file-traversal and race-condition risks, and `antigravity-init.sh` can overwrite arbitrary files when run from the wrong directory or in the presence of symlinks.
