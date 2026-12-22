@AGENTS.md

## Claude Code

- For non-trivial work (a new module, audio pipeline changes), show a short plan first, then implement.
- Start each task in a worktree via `EnterWorktree`. After merging, leave it with `ExitWorktree` (remove).
- After each change, run the smoke tests. Don't launch the GUI to verify. Ask the user to check it instead.
- Write scratch notes and plans in the session scratchpad, never in the repo.
- Only use subagents for broad searches. Do everything else inline.
- Add a rule to AGENTS.md only after a mistake repeats. Shared rules go in AGENTS.md, Claude-only rules go here.
