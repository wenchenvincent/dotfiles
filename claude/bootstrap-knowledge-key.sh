#!/usr/bin/env bash
# Get this machine access to the private knowledge repo, then clone it.
#
# Lives in this (public) repo because it must run BEFORE ~/claude_stuff exists. It adds
# no secret here: the private key stays in ~/.ssh, only the repo path is public.
#
# It owns the clone as well as the key, because the two are a chicken-and-egg pair and
# splitting them is what broke the second machine. `git clone git@github.com:...` offers
# only the default ~/.ssh/id_* identities, so a key named knowledge_deploy is never
# tried: the clone failed with "Permission denied (publickey)" however correctly the key
# was registered. And a fresh clone has no core.sshCommand, so every later sync would
# have failed the same way. The first machine never caught either one, because its repo
# was created in place with `gh repo create --source .` and this clone never ran.
#
# Idempotent: exits immediately once the clone exists and SSH works.

set -u
REPO=wenchenvincent/claude_stuff
DEST="$HOME/claude_stuff"
KEY="$HOME/.ssh/knowledge_deploy"
SSH_OPTS="-o IdentitiesOnly=yes -o StrictHostKeyChecking=accept-new -o BatchMode=yes"
GSC="ssh -i $KEY $SSH_OPTS"

[ -f /.dockerenv ] && exit 0            # containers use the host's clone via a mount
command -v ssh-keygen >/dev/null 2>&1 || { echo "knowledge: ssh-keygen missing" >&2; exit 0; }

# Pin the key inside the clone so cron needs no agent and no environment.
pin() { git -C "$DEST" config core.sshCommand "$GSC"; }

if [ -d "$DEST/.git" ]; then
  [ -n "$(git -C "$DEST" config --get core.sshCommand || true)" ] || { pin; echo "knowledge: pinned the deploy key in $DEST"; }
  exit 0
fi

mkdir -p "$HOME/.ssh" && chmod 700 "$HOME/.ssh"
if [ ! -f "$KEY" ]; then
  ssh-keygen -t ed25519 -N '' -C "claude-knowledge-sync@$(hostname -s)" -f "$KEY" -q || exit 0
  chmod 600 "$KEY"
fi

# Register it when gh is available; harmless if it is already registered.
if gh auth status >/dev/null 2>&1; then
  gh repo deploy-key add "$KEY.pub" --repo "$REPO" --allow-write --title "$(hostname -s)" >/dev/null 2>&1 \
    && echo "knowledge: deploy key registered for $(hostname -s)"
fi

# Re-test rather than trusting the registration: the key may have been added by hand, or
# from another machine, since the last run.
if ! GIT_SSH_COMMAND="$GSC" git ls-remote -q "git@github.com:$REPO.git" >/dev/null 2>&1; then
  echo "knowledge: this machine cannot reach $REPO yet." >&2
  echo "           Add this key as a deploy key WITH write access, then re-run ./install:" >&2
  cat "$KEY.pub" >&2
  exit 0
fi

if GIT_SSH_COMMAND="$GSC" git clone -q "git@github.com:$REPO.git" "$DEST"; then
  pin
  echo "knowledge: cloned $REPO to $DEST and pinned the deploy key"
else
  echo "knowledge: the key works but the clone failed; see above" >&2
fi
exit 0
