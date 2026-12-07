# Nachtlicht — notes for Claude sessions

- **Task tracking: GitHub issues** on `skomp/Nachtlicht` (decided 2026-12-07).
  Label every issue Claude creates `created-by-claude`.
- The repository is **public** (since 2026-12-07). Never register a self-hosted
  Actions runner for it; see `docs/ci.md`.
- Commits use the noreply identity `11364448+skomp@users.noreply.github.com`
  (set in this checkout's `.git/config`). History was rewritten on 2026-12-07
  to remove `Claude-Session:` trailers and hostname emails; never add a
  `claude.ai/code/session_*` URL to a commit or document.
- Releases are ad-hoc signed and built locally until a Developer ID exists:
  `docs/ci.md`, section "Ad-hoc release".
