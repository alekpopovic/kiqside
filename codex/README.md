# Kiqside · Codex development plan

[Start in Serbian](START-HERE.md) · [Task index](INDEX.md) · [All prompts](ALL-PROMPTS.md) · [Original offline board](Kiqside-Board.html) · [Backlog](backlog.csv)

This is the P0–P2 plan for the existing codebase. The version targets and performance goals are proposals. The first task checks the live checkout against the recorded RC5 baseline. Nothing is pre-approved or marked complete.

## Resume in Codex

Open the repository in Codex and enter one of these instructions.

> Nastavi sledeći Kiqside prompt po AGENTS.md. Proveri rezultat i ažuriraj napredak.

> Resume the next Kiqside task from AGENTS.md, verify it and update progress.

The active local task has priority over new tasks. The full prompt contains the operating agreement, technical chapter and acceptance criteria. Run one task per request unless the user asks for more. Inside Codex, execute the brief directly.

## Command line

From the repository root, use Python 3.10+ on Linux or macOS. The tracker uses only the standard library.

```sh
python3 codex/kiq.py verify
python3 codex/kiq.py doctor
python3 codex/kiq.py next
python3 codex/kiq.py prompt
python3 codex/kiq.py status --all
python3 codex/kiq.py board
```

For a separate terminal session, `python3 codex/kiq.py run` previews the command. Add `--execute` to run a single local task through an installed Codex CLI. The command uses the task's reasoning setting and a clean checkout. Manual review, lab, licensed and publishing steps are excluded. The standalone runner never auto-accepts a task.

## Progress between sessions

- `start K001` creates an ignored evidence draft. Repeating the command resumes work safely. Use `done K001` after completing and verifying the required evidence. The CLI never pushes or commits.
- Commit `codex/progress.json` alongside the corresponding changes to resume in another checkout. This file carries task states, source revisions and evidence digests. Review the Git diff before sharing. Git history preserves transitions. A new checkout can resume without the private reports. Keep those reports separately for audits.
- `codex/work/` is local. It contains drafts, accepted evidence, private blocker details and the live board. Emergency recovery and long-run validation use the original logs and a separate clean release worktree. Use `--repo /path/to/release-checkout` for K026–K032.
- Open `codex/work/Kiqside-Board.html` after running `board`. The tracked board is the original standalone snapshot. The generated board reflects current progress. The board works locally without a server.

## Check the tooling

```sh
python3 -B -m unittest discover -s codex/tests -v
node codex/tests/board.cjs
python3 codex/tools/compare.py codex/examples/synthetic.jsonl
```

The analyzer fixture is synthetic and cannot qualify a comparative claim. The long-run and release criteria are in the [release guide](docs/04-release.md).
