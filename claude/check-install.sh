#!/usr/bin/env bash
# Report what is and is not set up on this machine, and the next action for each gap.
#
# Exists because `./install` cannot: every knowledge step is `|| true` and lives inside
# ~/claude_stuff, so when the clone has not happened yet all four later steps fail with
# "No such file or directory", each is turned into a success, and the install prints
# "All tasks executed successfully" having done almost nothing. The only hint was the
# deploy key scrolling past. This says it plainly instead.
#
# Run any time: bash ~/dotfiles/claude/check-install.sh
RC=0
ok()   { printf '  \033[32mok\033[0m    %s\n' "$1"; }
bad()  { printf '  \033[31mMISS\033[0m  %s\n     -> %s\n' "$1" "$2"; RC=1; }
note() { printf '  --    %s\n' "$1"; }

# Printed unbuffered, so under ./install this block lands ABOVE dotbot's own log rather
# than beside its step line — hence the banner.
echo "──────── knowledge-flow install status ────────"
echo "machine: $(hostname -s)   user: $(whoami)"
echo

# --- config links ---
for t in settings.json CLAUDE.md commands; do
  p="$HOME/.claude/$t"
  if [ -L "$p" ]; then ok "~/.claude/$t is linked"
  elif [ -e "$p" ]; then bad "~/.claude/$t is a REAL file, so ./install refused to link it" \
      "mv '$p' '$p.local' && (cd ~/dotfiles && ./install)"
  else bad "~/.claude/$t missing" "cd ~/dotfiles && ./install"
  fi
done

# --- the knowledge repo: everything below depends on it ---
if [ -d "$HOME/claude_stuff/.git" ]; then
  ok "~/claude_stuff cloned"
  KNOW=1
else
  KNOW=
  if [ -f "$HOME/.ssh/knowledge_deploy.pub" ]; then
    bad "~/claude_stuff NOT cloned, but the deploy key exists locally" \
        "register this key on the repo (Settings > Deploy keys, ALLOW WRITE), then re-run ./install:
        $(cat "$HOME/.ssh/knowledge_deploy.pub" 2>/dev/null)"
  else
    bad "~/claude_stuff NOT cloned and no deploy key generated" "cd ~/dotfiles && ./install"
  fi
  note "every check below depends on the clone; skipping them"
fi

# --- runtime, needed by claude-mem ---
V=$(node -v 2>/dev/null | sed 's/v\([0-9]*\).*/\1/')
if [ "${V:-0}" -ge 20 ]; then ok "node $(node -v) (>= 20.12 required)"
else bad "node is ${V:-absent}, too old for claude-mem" "start one 'claude' session; the SessionStart hook installs node 22 + bun"
fi
command -v bun >/dev/null 2>&1 && ok "bun $(bun -v)" || bad "bun missing" "start one 'claude' session"

if [ -n "$KNOW" ]; then
  # --- memory ---
  if [ -f "$HOME/.claude-mem/claude-mem.db" ]; then
    fs=$(df -PT "$HOME/.claude-mem" 2>/dev/null | awk 'NR==2{print $2}')
    case "$fs" in nfs*) bad "claude-mem DB is on NFS ($fs)" "bash ~/claude_stuff/scripts/ensure-claude-mem.sh" ;;
                  *) ok "claude-mem DB on $fs (local)" ;; esac
  else
    bad "claude-mem has no database yet" "start one 'claude' session (it bootstraps itself)"
  fi

  # --- sync cron ---
  if crontab -l 2>/dev/null | grep -q knowledge-sync; then ok "sync cron installed"
  else bad "sync cron not installed" "bash ~/claude_stuff/scripts/ensure-sync-cron.sh" ; fi

  # --- skills ---
  n=$(find "$HOME/claude_stuff/skills" -name SKILL.md 2>/dev/null | wc -l)
  l=$(find "$HOME/.claude/skills" -maxdepth 1 -type l 2>/dev/null | wc -l)
  if [ "$n" -eq 0 ]; then note "no distilled skills in the repo yet, nothing to link"
  elif [ "$l" -ge "$n" ]; then ok "$l of $n distilled skill(s) linked into ~/.claude/skills"
  else bad "$n skill(s) in the repo, $l linked" "bash ~/claude_stuff/scripts/link-skills.sh" ; fi

  # --- can it actually reach the remote? ---
  if git -C "$HOME/claude_stuff" ls-remote -q origin HEAD >/dev/null 2>&1; then
    ok "deploy key works (origin reachable)"
  else
    bad "cannot reach origin from this machine" "check the deploy key is registered with WRITE access"
  fi
fi

echo
[ "$RC" -eq 0 ] && echo "All set." || echo "Fix the MISS lines above, top to bottom; later ones often clear themselves."
exit $RC
