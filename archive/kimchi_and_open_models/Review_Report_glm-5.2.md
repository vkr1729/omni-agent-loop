I'll conduct a comprehensive review of this codebase. Let me start by understanding the structure and then dive deep into the code across multiple dimensions in parallel.I've read the documentation and shell scripts. Now I need to read the Python orchestrator, which is the core logic file I haven't seen yet. Let me also check the scripts directory structure.Now I have the complete picture of all three executable files. Let me verify a few critical claims from the existing review reports against the actual code, starting with the `script -qc` behavior which was flagged as the most critical bug.The `script -qc` output IS captured — the deepseek review's "Bug 1" claim is a false positive. But I notice `^M` (carriage return) contamination from the pseudo-terminal. Let me verify a few more critical behaviors.Confirmed: `check-no-bugs` exits 1 for both "no bugs" AND "file not found" — the shell can't distinguish errors from clean reviews. Let me verify the bug-detection path and the status regex corruption issue.The status regex corruption is confirmed — it replaces `` `LOCKED.md` `` (a filename reference) instead of the actual status badge. Let me verify a few more issues.Confirmed both issues. Let me verify the `inject-bugfix` regex behavior with DOTALL and the `extract-bugfix` terminator issue.Confirmed the `extract-bugfix` captures trailing content when the end marker is missing. Let me verify the `execute_custom_review` account isolation inconsistency.I've now verified all the critical findings against the actual code. I have a complete picture. Let me compile the comprehensive review.

---

# Comprehensive Code Review: Omni Agent Loop

I've conducted a deep review of the three executable files (`build_and_test.sh`, `scripts/orchestrator.py`, `antigravity-init.sh`) plus supporting files. For each finding, I state the **assumption** that makes it a bug, with **concrete evidence** from the code. I also correct several false positives from the prior review reports.

---

## CRITICAL — Security & Data Integrity

### 1. `check-no-bugs` Treats Errors as Clean Reviews
**Assumption:** A non-zero exit code from `check-no-bugs` means "no bugs found," not "an error occurred."

**Evidence:** `orchestrator.py:166` and `build_and_test.sh:1051`:
```python
# orchestrator.py — FileNotFoundError exits 1, same as "no bugs"
except FileNotFoundError:
    print(f"Error: Review file not found: {review_path}", file=sys.stderr)
    sys.exit(1)  # ← Same exit code as "no bugs found"
```
```bash
# build_and_test.sh — non-zero is treated as "clean review"
if python3 scripts/orchestrator.py check-no-bugs "$PROJECT_DIR/.review_output.md"; then
    log_warn "Review found bugs — injecting bugfix plan..."
else
    log_success "Clean review — no bugs found!"  # ← Crashes land here too
```

I verified this: `check-no-bugs /nonexistent_file` exits 1, and the shell reports "Clean review — no bugs found!" Any Python crash, missing file, or permission error is silently treated as a bug-free review, potentially shipping broken code. The `mark-bugfix-complete` call that follows then marks the plan as complete.

### 2. Status Regex Corrupts Arbitrary Plan Content
**Assumption:** The keywords `LOCKED`, `EXECUTING`, etc. only appear inside the status badge backticks, nowhere else in the plan.

**Evidence:** `orchestrator.py:287`:
```python
status_pattern = r'`[^`]*?(?:LOCKED|EXECUTING|BUGFIX PLANNED|EXECUTION COMPLETE|NOT STARTED)[^`]*`'
new_status = '`🐛 BUGFIX PLANNED`'
new_plan = re.sub(status_pattern, new_status, new_plan, count=1)
```

I verified this with a test plan containing `` `LOCKED.md` `` as a filename reference. The regex matched `` `LOCKED.md` `` (the first backtick-enclosed string containing "LOCKED") and replaced it with `` `🐛 BUGFIX PLANNED` ``, corrupting the content while leaving the actual status badge `` `🔒 LOCKED` `` untouched. With `count=1`, only the first match is replaced — which may not be the status badge.

### 3. `mark-bugfix-complete` Fails on `🔒 LOCKED` Status
**Assumption:** `mark-bugfix-complete` should handle all active statuses, including `🔒 LOCKED`.

**Evidence:** `orchestrator.py:269-272`:
```python
new_content, count = re.subn(r'(🐛\s*BUGFIX PLANNED|💻\s*EXECUTING)', r'✅ EXECUTION COMPLETE', content, count=1)
if count == 0:
    print("Error: Could not find active status to mark complete.", file=sys.stderr)
    sys.exit(1)
```

I verified: a plan with status `` `🔒 LOCKED` `` produces `count=0` and exits 1 with an error. The `🔒 LOCKED` status is a valid active state (it's in the `check-active` regex at line 161), but `mark-bugfix-complete` doesn't recognize it. If tests pass while the status is still `🔒 LOCKED` (e.g., the executor didn't update the status), the completion marking fails.

### 4. `execute_custom_review` for agy Lacks Account Isolation
**Assumption:** `--review-cli agy` should use the same account isolation as the waterfall router.

**Evidence:** Compare `execute_review_via_agy` (line 645) with `execute_custom_review` (line 685):

```bash
# execute_review_via_agy — sets HOME for account isolation
(cd /tmp && DBUS_SESSION_BUS_ADDRESS=/nonexistent HOME="$config_dir" script -qc "agy ..." /dev/null > "$output_file")

# execute_custom_review — NO HOME set, uses default account
(cd /tmp && DBUS_SESSION_BUS_ADDRESS=/nonexistent script -qc "agy ..." /dev/null > "$output_file")
```

The custom review path doesn't set `HOME`, so agy uses the default `$REAL_HOME` instead of the isolated account directories (`$AGY_ACCOUNT_1`/`$AGY_ACCOUNT_2`). This means it may fail to authenticate, use the wrong account's quota, or load workspace files from the wrong home directory. The non-script fallback is also missing `agy_for_account`.

### 5. `script -qc` PTY Contaminates Review Output
**Assumption:** The `script` command's output is clean text suitable for regex parsing.

**Evidence:** `build_and_test.sh:645, 685`:
```bash
script -qc "agy ..." /dev/null > "$output_file"
```

I tested `script -qc "echo hello" /dev/null > output.txt` and the output contained `^M` (carriage return) characters: `hello^M`. The `script` command creates a pseudo-terminal, which causes:
- Carriage returns (`\r`) appended to lines
- Potential ANSI escape sequences (colors, cursor movement) if agy detects the PTY and enables colored output
- `2>&1` inside the `script -qc` string mixes stderr (progress bars, warnings) with the review output

These contaminants can break the regex parsers in `check-no-bugs` and `extract-bugfix`. For example, `### End of Bugfix Plan\r` may not match `###?\s*End of Bugfix Plan` reliably.

**Correction of prior review:** The deepseek review claimed the output is "permanently lost" — this is a **false positive**. The output IS captured in `$output_file` (I verified this). The real issue is contamination, not loss.

### 6. Predictable Temp Files Enable Symlink Attacks
**Assumption:** `/tmp` is private and `$$` (PID) provides sufficient entropy.

**Evidence:** `build_and_test.sh:591, 595, 643, 685`:
```bash
"/tmp/headroom_diff_$$"
"/tmp/headroom_test_$$"
"/tmp/agy_prompt_$$"
```

On multi-user systems, an attacker can pre-create symlinks at these predictable paths. When the script runs with a known PID, `cp "$prompt_file" "$tmp_prompt"` follows the symlink and overwrites the target file. The fix is `mktemp`.

### 7. `IMPL_PLAN` Environment Variable Allows Arbitrary File Read/Write
**Assumption:** `IMPL_PLAN` is always a safe workspace-relative path.

**Evidence:** `orchestrator.py:151`:
```python
plan_path = os.environ.get("IMPL_PLAN", "implementation_plan.md")
```

`inject-bugfix` both reads and writes to `plan_path`. Setting `IMPL_PLAN=/etc/cron.d/malicious` would cause the orchestrator to write bugfix content to that path. The shell script sets `IMPL_PLAN` as a shell variable (line 96) but never exports it, so the Python script uses the default — but if someone exports `IMPL_PLAN` in the environment, it's used without validation.

### 8. `curl | bash` Without Integrity Verification
**Assumption:** HTTPS alone is sufficient to ensure the installer hasn't been tampered with.

**Evidence:** `build_and_test.sh:285`:
```bash
curl -fsSL https://antigravity.google/cli/install.sh | bash
```

No checksum verification, no download-then-verify pattern. A compromised CDN, MITM attack, or DNS hijack executes arbitrary code with the user's privileges. This is a common but real supply-chain risk.

---

## HIGH — Logic & Correctness

### 9. `extract-bugfix` Captures Trailing Content When End Marker Is Missing
**Assumption:** The review model always outputs `### End of Bugfix Plan`.

**Evidence:** `orchestrator.py:189`:
```python
match = re.search(r'(?i)(###?\s*(?:🐛\s*)?Bugfix Plan.*?)(?=###?\s*End of Bugfix Plan|(?:\n---)|\n##\s|$)', review_content, re.DOTALL)
```

I verified: when the review output lacks the `### End of Bugfix Plan` marker, the `$` alternative in the lookahead matches at end-of-string, capturing everything from the bugfix heading to the end — including trailing commentary, model disclaimers, or unrelated text. This contaminated content gets injected into `implementation_plan.md`.

### 10. `check-no-bugs` False Positive on Prose
**Assumption:** "Bugfix Plan" only appears as a heading, never in prose.

**Evidence:** `orchestrator.py:169`:
```python
bugfix_section = re.search(r'(?i)(?:🐛\s*)?Bugfix Plan(.*?)(?:End of Bugfix Plan|$)', content, re.DOTALL)
```

I verified: the text "This is not a Bugfix Plan section" matches the regex. While no `#### Bug N:` patterns were found in my test (so the result was correct by accident), a review output containing prose like "Refer to the Bugfix Plan section. #### Bug 1: ..." would trigger a false positive, injecting a non-existent bugfix plan.

### 11. `inject-bugfix` and `extract-bugfix` Use Inconsistent Regex Patterns
**Assumption:** Both commands parse the same review format.

**Evidence:**
- `check-no-bugs` (line 169): `r'(?i)(?:🐛\s*)?Bugfix Plan'` — no heading prefix required
- `extract-bugfix` (line 189): `r'(?i)(###?\s*(?:🐛\s*)?Bugfix Plan'` — requires `##` or `###` prefix
- `inject-bugfix` (line 234): `r'(##\s*🐛\s*Bugfix Plan'` — requires exactly `##` with emoji

A review output with `Bugfix Plan` (no heading) is detected by `check-no-bugs` but not extracted by `extract-bugfix`, causing the shell script to fall back to using the full review output as the bugfix content.

### 12. No Atomic File Writes
**Assumption:** File writes complete atomically and can't be interrupted.

**Evidence:** `orchestrator.py:263-264, 274, 291`:
```python
with open(plan_path, 'w', encoding='utf-8') as f:
    f.write(new_plan)
```

If the process is killed mid-write (power failure, OOM kill, SIGKILL), `implementation_plan.md` is left partially written — corrupted. For a system designed to run unattended overnight, this is a real risk. The fix is write-to-temp-then-rename (`os.replace`).

### 13. Read-Modify-Write Race on `implementation_plan.md`
**Assumption:** Only one process touches the plan at a time.

**Evidence:** `orchestrator.py:222-246` (inject-bugfix) and `267-275` (mark-bugfix-complete) both read the full plan, modify in memory, and write back. If two instances of `build_and_test.sh` run concurrently (e.g., in CI/CD or by accident), they read the same version, make different modifications, and the last write clobbers the first. No file locking is used.

### 14. `git add -N .` Mutates Git Index Without Cleanup
**Assumption:** `git add -N` is temporary and harmless.

**Evidence:** `build_and_test.sh:414`:
```bash
git add -N . 2>/dev/null || true
```

This stages all untracked files as "intent to add" in the git index. After the script exits, `git status` shows these files as new files in the index. There's no corresponding `git reset` to undo this. The user's git state is permanently modified. The `cleanup()` function (line 154) only removes temp files, not git state.

### 15. `max_turns` Parameter Silently Discarded
**Assumption:** The `max_turns` parameter limits CLI execution.

**Evidence:** `build_and_test.sh:860`:
```bash
run_executor() {
    local max_turns="$1"    # ← Accepted but never used
    ...
    if [ "$IMPL_CLI" = "agy" ]; then
        agy --model "$IMPL_MODEL" --dangerously-skip-permissions -i "/goal Execute" < /dev/null || cmd_exit=$?
        # ↑ max_turns not passed
```

`execute_fix` calls `run_executor 80` and `execute_initial_plan` calls `run_executor 150`, but the value is never passed to any CLI backend (agy, claude, kimchi, or the generic fallback). The CLIs run with their own default limits, which may differ from the caller's intent. The `cmd_exit -eq 8` check (line 906) for "max turns" will never trigger because no limit is enforced.

### 16. `compress` Doesn't Handle `headroom.compress()` Errors
**Assumption:** `headroom.compress()` always returns a non-empty list with well-formed message dicts.

**Evidence:** `orchestrator.py:350-351`:
```python
res = headroom.compress(messages, model=model, compress_user_messages=True)
print(res.messages[0]["content"])  # ← IndexError if empty, KeyError if no "content"
```

No try/except around the library call. If headroom returns an empty messages list, unexpected structure, or raises an exception, the script crashes with an unhandled error. The shell script redirects stdout to a diff/test source file, so the error output (if any) corrupts the review prompt.

### 17. Compression Failure Corrupts Review Prompt
**Assumption:** The `compress` command always succeeds when headroom is available.

**Evidence:** `build_and_test.sh:591-594`:
```bash
diff_source="/tmp/headroom_diff_$$"
python3 scripts/orchestrator.py compress "$DIFF_FILE" diff "$compress_model" > "$diff_source"
```

If `compress` crashes (see #16), Python's traceback goes to stderr (not captured), and `$diff_source` receives whatever was on stdout before the crash — potentially empty or partial content. The review model then receives an empty or corrupted diff, with no warning that compression failed.

### 18. No Preflight Check for `python3` or `orchestrator.py`
**Assumption:** `python3` and `scripts/orchestrator.py` are always available.

**Evidence:** `build_and_test.sh:241-266` — `preflight_check_tools` only verifies `git` and `$IMPL_CLI`. If `python3` is missing or `scripts/orchestrator.py` was deleted, the script fails late — after `execute_initial_plan` has already run the executor and potentially modified code. The `check-active` call at line 983 would fail, and under `set -e`, the script would abort with a confusing error.

---

## MEDIUM — Robustness & Performance

### 19. `preflight_check_agy` Burns 2 API Calls Per Invocation
**Assumption:** Authentication must be verified on every run.

**Evidence:** `build_and_test.sh:215-226`:
```bash
if ! agy_for_account "$AGY_ACCOUNT_1" -p "reply with OK" --print-timeout 15s &>/dev/null; then return 1; fi
if ! agy_for_account "$AGY_ACCOUNT_2" -p "reply with OK" --print-timeout 15s &>/dev/null; then return 1; fi
```

Two API calls per invocation, even in dry-run mode (the dry-run check is in `check_agy_account`, not here). In a loop with 2 fix iterations, this wastes 4+ API calls just on preflight.

### 20. `check_agy_account` Optimistic Fallthrough
**Assumption:** If quota can't be parsed, the account is available.

**Evidence:** `build_and_test.sh:538`:
```bash
log_warn "${label}: Could not parse quota — will attempt and catch errors"
return 0
```

If the `/usage` output format changes or `grep -oP` fails, the function returns 0 (available), routing reviews to a potentially exhausted account. The actual API call fails later, wasting time before the waterfall fallback kicks in.

### 21. Version Stamp Accumulates on Repeated `--update`
**Assumption:** `--update` is idempotent.

**Evidence:** `antigravity-init.sh:97-104`:
```bash
for f in GEMINI.md CLAUDE.md AGENTS.md KIMCHI.md build_and_test.sh REVIEW_PROMPT_TEMPLATE.md scripts/orchestrator.py; do
    case "$f" in
        *.md)   echo -e "\n<!-- template-version: ${TEMPLATE_VERSION} -->" >> "$PROJECT_DIR/$f" ;;
```

No check for existing version stamp. Running `--update` three times appends three identical version comments to each file.

### 22. `grep` Without `-F` in .gitignore Check
**Assumption:** `.gitignore` entries are literal strings, not regex.

**Evidence:** `antigravity-init.sh:100-101`:
```bash
if ! grep -q "^${entry}$" "$PROJECT_DIR/.gitignore" 2>/dev/null; then
```

Entries like `REVIEW_PROMPT_TEMPLATE.md` contain `.` (regex wildcard). While this rarely causes problems in practice (the `.` matches itself), entries like `.review_output.md` could theoretically match `Xreview_output.md`. The fix is `grep -Fq`.

### 23. Incomplete Cleanup — Headroom Temp Files Not in `cleanup()`
**Assumption:** All temp files should be removed on exit.

**Evidence:** `build_and_test.sh:154-157`:
```bash
cleanup() {
    rm -f "$PROJECT_DIR/.review_output.md" \
          "$PROJECT_DIR/.review_prompt_hydrated.md" \
          "$PROJECT_DIR/.extracted_bugfix.md" \
          "/tmp/agy_prompt_$$"
    # ← Missing: /tmp/headroom_diff_$$, /tmp/headroom_test_$$
}
```

The headroom temp files are cleaned up inline in `build_review_prompt()`, but if the script is killed between creation and inline cleanup, they leak. Adding them to `cleanup()` would handle abnormal termination.

### 24. `content_type` Parameter Ignored in `compress`
**Assumption:** The `content_type` parameter affects compression behavior.

**Evidence:** `orchestrator.py:292-293`:
```python
content_type = sys.argv[3]  # ← Accepted but never used
model = sys.argv[4] if len(sys.argv) >= 5 else "claude-opus"
```

The shell script passes `diff` or `log` as the content type, but the Python code ignores it entirely. The compression treats diffs and logs identically, which may produce suboptimal compression for code diffs.

### 25. SQLite Cache Grows Without Bound
**Assumption:** Cache size is negligible.

**Evidence:** `orchestrator.py:21-145` — `INSERT OR REPLACE` with no TTL enforcement, no eviction, no size limit. The `ttl` column exists in the schema but is never checked. Long-term use can fill the disk at `~/.antigravity/headroom.db`.

### 26. `items()` N+1 Query Pattern
**Assumption:** The cache is small.

**Evidence:** `orchestrator.py:137-144`:
```python
def items(self) -> list[tuple[str, Any]]:
    keys = self.keys()  # 1 query
    res = []
    for k in keys:
        val = self.get(k)  # N queries
        if val:
            res.append((k, val))
    return res
```

Fetches all keys, then queries each individually. For large caches, this is N+1 SQLite round trips. A single `SELECT *` would suffice.

### 27. `estimate_tokens` Result Not Used for Routing
**Assumption:** The token estimate influences routing decisions.

**Evidence:** `build_and_test.sh:573` exports `ESTIMATED_TOKENS`, but `route_review()` and `check_agy_account()` never reference it. Routing is based solely on quota percentage, not on whether the account has enough quota for the estimated payload size. The entire estimation phase is decorative.

### 28. `grep -oP` Not Portable (macOS/BSD)
**Assumption:** The system has GNU grep with PCRE support.

**Evidence:** `build_and_test.sh:529, 533`:
```bash
remaining_pct=$(echo "$usage_output" | grep -i "opus" | grep -oP '\d+(?=\s*%\s*remaining|\s*%\s*left)' | head -1)
```

`grep -P` (Perl-compatible regex) is not available on macOS (BSD grep). On macOS, this silently fails, and the function falls through to the optimistic case (#20).

### 29. `script -qc` Syntax Not Portable (macOS/BSD)
**Assumption:** The system runs Linux with util-linux `script`.

**Evidence:** `build_and_test.sh:645, 685`:
```bash
script -qc "agy ..." /dev/null > "$output_file"
```

macOS BSD `script` uses different syntax (`script -q /dev/null command args`, no `-c` flag). On macOS, this command fails, and the non-script fallback is used instead — but the fallback in `execute_custom_review` doesn't set `HOME` (see #4).

### 30. Bare Exception Handler Hides Bugs
**Assumption:** Only `json.JSONDecodeError` should be caught.

**Evidence:** `orchestrator.py:68-70`:
```python
try:
    search_queries = json.loads(row_dict["search_queries"]) if row_dict["search_queries"] else []
except Exception:
    search_queries = []
```

Catches all exceptions including `TypeError`, `KeyError`, `AttributeError`, etc. A corrupted database row or API change would be silently swallowed, making debugging difficult.

---

## LOW — Code Quality & Design

### 31. `check-no-bugs` Inverted Exit Code Convention
**Assumption:** Unix convention: exit 0 = success = "no bugs."

**Evidence:** `orchestrator.py:200, 203` — exit 0 means "bugs found," exit 1 means "no bugs." The command name `check-no-bugs` suggests exit 0 should mean "no bugs found." The shell code handles it correctly, but any external caller would misinterpret the exit code. The `success_criteria.md` SC-08 confirms: `check-no-bugs /dev/null` returns 1 (no bugs → exit 1).

### 32. `archive-plan` Doesn't Clear Plan After Archiving
**Assumption:** Archiving should reset the plan for the next task.

**Evidence:** `orchestrator.py:253-258` — appends the plan to `execution_history.md` but leaves `implementation_plan.md` unchanged. The next `archive-plan` call re-archives the same plan.

### 33. README Model Defaults Stale vs. Code
**Assumption:** Documentation matches code.

**Evidence:** `README.md` table shows `kimi-k2.6` as default kimchi model, but `build_and_test.sh:30` sets `DEFAULT_KIMCHI_MODEL="multi-model"`. The README also references "Gemini 3.5 Flash" and "Gemini 3.1 Pro" in different places, while the code uses "Gemini 3.1 Pro (High)".

### 34. `TEST_CMD` Default `npm test` Useless for This Project
**Assumption:** The default test command works out of the box.

**Evidence:** `build_and_test.sh:24`: `TEST_CMD="npm test"`. The `TEST_REPORT.md` confirms: `npm test` fails with ENOENT because there's no `package.json`. The project has no test infrastructure for validating the shell scripts themselves. The `success_criteria.md` has bash syntax checks (`bash -n`) but they're not wired into `TEST_CMD`.

### 35. `--yolo` Flag Not Universal in Generic CLI Fallback
**Assumption:** All CLIs support `--yolo`.

**Evidence:** `build_and_test.sh:892`:
```bash
$IMPL_CLI --model "$IMPL_MODEL" --yolo "/goal Execute" < /dev/null || cmd_exit=$?
```

The generic `else` branch assumes arbitrary CLIs accept `--yolo` and `/goal` as a command. The `cmd` wrapper (line 67) doesn't support `--yolo`. For `--impl-cli cmd`, this runs `cmd --model minimax-m3 --yolo "/goal Execute"`, which may error on the `--yolo` flag.

### 36. `agy_for_account` Fails on Zero Args Under `set -e`
**Assumption:** The function is always called with at least one argument.

**Evidence:** `build_and_test.sh:83-87`:
```bash
agy_for_account() {
    local acct_dir="$1"  # ← Empty if no args
    shift                 # ← Fails with "shift: 1: shift count out of range" under set -e
```

If called with zero arguments, `shift` fails and `set -e` aborts the script. No argument count validation.

### 37. `run_setup` Doesn't Verify `headroom-ai` Installation
**Assumption:** The pip/uv install always succeeds.

**Evidence:** `build_and_test.sh:298-310` — installs headroom-ai but doesn't verify the import works afterward. If the installation fails silently (e.g., ABI incompatibility with `PYO3_USE_ABI3_FORWARD_COMPATIBILITY`), the `has-headroom` check fails later and compression is silently disabled.

### 38. `--break-system-packages` Bypasses PEP 668
**Assumption:** Bypassing PEP 668 protection is safe.

**Evidence:** `build_and_test.sh:306-308`:
```bash
if python3 -m pip install --help 2>&1 | grep -q "break-system-packages"; then
    break_flag="--break-system-packages"
fi
PYO3_USE_ABI3_FORWARD_COMPATIBILITY=1 python3 -m pip install --user $break_flag headroom-ai
```

This can destabilize the system Python installation on Debian/Ubuntu. A virtual environment (`uv venv`) would be safer, and the code already checks for `uv` but falls back to system pip.

### 39. `get_compression_store` Return Value Not Used
**Assumption:** `get_compression_store(backend=backend)` registers the backend globally as a side effect.

**Evidence:** `orchestrator.py:347-348`:
```python
backend = SQLiteCompressionBackend(db_path)
get_compression_store(backend=backend)  # ← Return value discarded
```

If `get_compression_store` doesn't register the backend globally (e.g., it returns a store object that must be used explicitly), the custom SQLite backend is never used, and compression falls back to headroom's default in-memory store.

---

## Corrections of Prior Review False Positives

1. **Deepseek Bug 1 ("agy review output silently discarded when `script` is available")** — **FALSE POSITIVE.** I verified that `script -qc "echo hello" /dev/null > output.txt` DOES capture the command output in `output.txt`. The output is not lost. The real issue is PTY contamination (carriage returns, potential ANSI escapes), not data loss.

2. **Kimi #2 ("unquoted CLI variables enable command injection")** — **PARTIALLY INCORRECT.** Unquoted `$REVIEW_CLI` in command position does NOT enable semicolon-based command injection. In bash, `$x` where `x="cmd; rm -rf /"` tries to execute a command literally named `cmd;` — the semicolon is not interpreted as a command separator after variable expansion. The real risks are word splitting (spaces create unexpected arguments) and glob expansion (wildcards expand). These are robustness issues, not injection vulnerabilities.

3. **Qwen #4 ("off-by-one in iteration counter, 3 total instead of 2")** — **NOT A BUG.** With `MAX_FIX_ITERATIONS=2`, the loop runs 3 capture iterations (0, 1, 2) but only 2 fix attempts (at iterations 1 and 2). Iteration 0 is the initial test run. The labeling "Fix Iteration 1/2" and "Fix Iteration 2/2" is correct. This is intentional design, not an off-by-one.

---

## Summary

| Severity | Count | Key Themes |
|----------|-------|------------|
| Critical | 8 | Error-as-success, data corruption, missing isolation, supply chain |
| High | 10 | Missing error handling, race conditions, state mutation, silent failures |
| Medium | 12 | Portability, performance, quota waste, cache management |
| Low | 9 | API design, documentation drift, defensive programming |

The most impactful issues are **#1** (errors treated as clean reviews — can ship broken code), **#2** (status regex corrupts plan content — destroys the "second brain"), and **#4** (custom review lacks account isolation — reviews fail silently). The `script -qc` PTY contamination (#5) is a subtle but pervasive issue that affects every agy-based review on Linux.
