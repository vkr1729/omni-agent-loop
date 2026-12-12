# Success Criteria

---

## 🏗️ Professional Quality & Production Standards

| # | Criterion | Verification Command | Pass Condition |
|---|-----------|----------------------|----------------|
| SC-01 | **Syntax:** `build_and_test.sh` parses without errors | `bash -n ~/.antigravity/templates/build_and_test.sh` | Exit code 0 |
| SC-02 | **Syntax:** `orchestrator.py` parses without errors | `python3 -c "import ast; ast.parse(open(os.path.expanduser('~/.antigravity/templates/scripts/orchestrator.py')).read())"` | Exit code 0 |
| SC-03 | **Syntax:** `antigravity-init.sh` parses without errors | `bash -n ~/.antigravity/templates/antigravity-init.sh` | Exit code 0 |
| SC-04 | **DRY:** No duplicated logic | Manual review — no identical code blocks | All logic extracted |
| SC-05 | **Surgical:** Only planned files touched | `git diff --name-only` in templates repo | Only 4 files: `build_and_test.sh`, `scripts/orchestrator.py`, `REVIEW_PROMPT_TEMPLATE.md`, `antigravity-init.sh` |

---

## 🔧 Bug Fix Criteria

| # | Criterion | Verification Method | Status |
|---|-----------|---------------------|--------|
| SC-06 | **Task 1:** `Any` is imported in orchestrator.py | `grep "from typing import Any" scripts/orchestrator.py` | ⏳ PENDING |
| SC-07 | **Task 2:** `agy_for_account` has no if/else dead code | `grep -c "if.*AGY_ACCOUNT_2" build_and_test.sh` returns 0 in the function | ⏳ PENDING |
| SC-08 | **Task 3:** `check-no-bugs` subcommand exists | `python3 scripts/orchestrator.py check-no-bugs /dev/null; echo $?` returns 1 | ⏳ PENDING |

---

## 🔧 Design Gap Criteria

| # | Criterion | Verification Method | Status |
|---|-----------|---------------------|--------|
| SC-09 | **Task 4:** `compress` accepts optional model arg | `python3 scripts/orchestrator.py compress --help` or source inspection | ⏳ PENDING |
| SC-10 | **Task 5:** No `head -c 50000` in build_and_test.sh | `grep "head -c 50000" build_and_test.sh` returns no matches | ⏳ PENDING |
| SC-11 | **Task 6:** `inject-bugfix` preserves existing plan sections | Source inspection — no full-file overwrite | ⏳ PENDING |
| SC-12 | **Task 7:** Review calls have 300s timeout | `grep "print-timeout 300s" build_and_test.sh` returns matches | ⏳ PENDING |
| SC-13 | **Task 8:** trap cleanup handler exists | `grep "trap cleanup" build_and_test.sh` returns match | ⏳ PENDING |
| SC-14 | **Task 9:** `capture_changes` returns distinct exit codes | Source inspection | ⏳ PENDING |

---

## 🔧 Feature Criteria

| # | Criterion | Verification Method | Status |
|---|-----------|---------------------|--------|
| SC-15 | **Task 10:** `antigravity-init.sh --update` flag exists | `bash antigravity-init.sh --help` shows --update | ⏳ PENDING |
| SC-16 | **Task 11:** `build_and_test.sh --only-review` flag exists | `bash build_and_test.sh --help` shows --only-review | ⏳ PENDING |
| SC-17 | **Task 12:** `{{HEADROOM_NOTE}}` placeholder in template | `grep "HEADROOM_NOTE" REVIEW_PROMPT_TEMPLATE.md` returns match | ⏳ PENDING |
| SC-18 | **Task 13:** SKILLS.md in gitignore entries | `grep "SKILLS.md" antigravity-init.sh` returns match in IGNORE_ENTRIES | ⏳ PENDING |
