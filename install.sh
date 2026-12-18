#!/usr/bin/env bash
set -euo pipefail

REPO=https://github.com/guillaumebriday/dotfiles.git
LOCK=~/.dotfiles-install.lock

# Order matters: brew brings the tools the later steps rely on.
STEPS=(brew apps zsh macos git vim ssh ruby hosts iterm vscodium)

describe_step () {
  case "$1" in
    brew)  echo "Homebrew, then the command line tools in brew/Brewfile.core" ;;
    apps)  echo "the applications and casks in brew/Brewfile" ;;
    zsh)   echo "Oh My Zsh, .zshrc and .zprofile" ;;
    macos) echo "macOS system preferences, needs your password" ;;
    git)   echo "git config files" ;;
    vim)   echo ".vimrc" ;;
    ssh)   echo "SSH config" ;;
    ruby)  echo ".gemrc and .irbrc" ;;
    hosts) echo "the update-hosts helper" ;;
    iterm) echo "iTerm2 preferences, close iTerm2 first" ;;
    vscodium) echo "VSCodium settings, keybindings and extensions" ;;
  esac
}

usage () {
  cat <<USAGE
usage: install.sh [-i] [step...]

Steps, in the order they run:
  ${STEPS[*]}

  -i, --interactive  ask which steps to run, then which packages and apps the
                     brew and apps steps install (install.sh -i apps asks
                     only about the apps)
  -h, --help         this message

On a brand new machine, run it straight from GitHub. It asks what you want and
clones the repo into ~/dotfiles:

  curl -fsSL https://raw.githubusercontent.com/guillaumebriday/dotfiles/master/install.sh | bash

Naming steps skips the questions, after -s -- in the curl form:

  curl -fsSL .../install.sh | bash -s -- git vim

Every step is idempotent, so re-running any of this is safe. Restart your
computer once the whole thing has finished.
USAGE
}

# Piped from curl, so there is no repo on disk yet: get one, then hand over to
# the checked-out copy so every step runs from a real file.
bootstrap () {
  if ! xcode-select -p >/dev/null 2>&1; then
    echo "==> Installing the Command Line Tools, git comes with them"
    xcode-select --install
    echo
    echo "Finish that installer, then run this command again."
    exit 1
  fi

  if [ -d ~/dotfiles ]; then
    echo "==> Updating the existing ~/dotfiles"

    # Local work in there is the user's, not ours to rebase or stash away
    if ! git -C ~/dotfiles pull --ff-only; then
      echo "Could not fast-forward ~/dotfiles, running the copy that is there"
    fi
  else
    echo "==> Cloning $REPO into ~/dotfiles"
    git clone "$REPO" ~/dotfiles
  fi

  # No arguments means nothing was chosen yet, so ask. stdin is the script
  # itself here, so the steps need the terminal handed back to them.
  if [ $# -eq 0 ]; then
    set -- --interactive
  fi

  if { true </dev/tty; } 2>/dev/null; then
    exec bash ~/dotfiles/install.sh "$@" </dev/tty
  fi

  exec bash ~/dotfiles/install.sh "$@"
}

# Prints the chosen steps on stdout, see checklist in lib/pick.sh
pick_steps () {
  local step labels=() chosen i

  for step in "${STEPS[@]}"; do
    case "$step" in
      # Unticking these is how people try to trim them, say where that happens
      brew|apps) labels+=("$(printf '%-5s  %s \033[2m(pick which on the next screen)\033[0m' "$step" "$(describe_step "$step")")") ;;
      *) labels+=("$(printf '%-5s  %s' "$step" "$(describe_step "$step")")") ;;
    esac
  done

  chosen=$(checklist "What would you like to install?" "${labels[@]}") || exit 130

  for i in $chosen; do
    echo "${STEPS[i]}"
  done
}

# One install at a time: a second run alongside the first would have two brews
# fighting over the same prefix.
acquire_lock () {
  local pid

  if mkdir "$LOCK" 2>/dev/null; then
    echo $$ >"$LOCK/pid"
    owns_lock=1
    return
  fi

  pid=$(cat "$LOCK/pid" 2>/dev/null || echo "")

  if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
    echo "An install is already running (pid $pid)." >&2
    exit 1
  fi

  echo "Ignoring the lock left behind by a run that did not finish"
  rm -rf "$LOCK"
  mkdir "$LOCK"
  echo $$ >"$LOCK/pid"
  owns_lock=1
}

# Another run's lock is not ours to remove, hence the flag
cleanup () {
  if [ "$owns_lock" -eq 1 ]; then
    rm -rf "$LOCK"
  fi

  if [ -n "$workdir" ]; then
    rm -rf "$workdir"
  fi
}

# Hands the step a trimmed copy of its Brewfile through the variable it reads,
# so the tracked file is never edited for one machine
choose_packages () {
  local var=$1 file=$2 label=$3

  # Somebody already pointed the step at their own copy, so pick from that
  if [ -n "${!var:-}" ]; then
    file=${!var}
  fi

  if [ -z "$workdir" ]; then
    workdir=$(mktemp -d)
  fi

  pick_brew_entries "$file" "Which $label should be installed?" >"$workdir/$var"
  export "${var}=$workdir/$var"
}

run_step () {
  echo
  echo "==> $1"

  case "$1" in
    brew)  ~/dotfiles/brew/brew.sh ;;
    apps)  ~/dotfiles/brew/apps.sh ;;
    zsh)   ~/dotfiles/zsh/zsh.sh ;;
    macos) ~/dotfiles/macOS/macos.sh ;;
    git)   ~/dotfiles/git/git.sh ;;
    vim)   ~/dotfiles/vim/vim.sh ;;
    ssh)   ~/dotfiles/ssh/ssh.sh ;;
    ruby)  ~/dotfiles/ruby/ruby.sh ;;
    hosts) ~/dotfiles/hosts/hosts.sh ;;
    iterm)
      # iTerm2 rewrites its preferences on quit, so it would undo this.
      # pgrep does not see GUI apps reliably, ask the app itself instead.
      if [ "$(osascript -e 'application "iTerm" is running' 2>/dev/null)" = "true" ]; then
        echo "iTerm2 is running and would overwrite these settings. Skipping."
        echo "Close it and run: install.sh iterm"
        return
      fi

      ~/dotfiles/iTerm2/iterm.sh
      ;;
    vscodium) ~/dotfiles/vscodium/vscodium.sh ;;
    *)
      echo "Unknown step: $1" >&2
      return 1
      ;;
  esac
}

# BASH_SOURCE is unset only when bash is reading the script from stdin
if [ -z "${BASH_SOURCE[0]:-}" ]; then
  bootstrap "$@"
fi

interactive=0
owns_lock=0
workdir=""
trap cleanup EXIT

while [ $# -gt 0 ]; do
  case "$1" in
    -h|--help)        usage; exit 0 ;;
    -i|--interactive) interactive=1; shift ;;
    -*)
      echo "Unknown option: $1" >&2
      echo >&2
      usage >&2
      exit 1
      ;;
    *) break ;;
  esac
done

if [ "$interactive" -eq 1 ]; then
  # shellcheck source=lib/pick.sh
  source ~/dotfiles/lib/pick.sh
fi

if [ "$interactive" -eq 1 ] && [ $# -eq 0 ]; then
  selected=()
  chosen_steps=$(pick_steps) || exit 130

  while read -r step; do
    [ -n "$step" ] && selected+=("$step")
  done <<<"$chosen_steps"

  if [ ${#selected[@]} -eq 0 ]; then
    echo "Nothing selected, so nothing to do."
    exit 0
  fi

  set -- "${selected[@]}"
fi

if [ $# -eq 0 ]; then
  set -- "${STEPS[@]}"
fi

# Validate up front so a typo cannot fail halfway through the bootstrap
for step in "$@"; do
  case " ${STEPS[*]} " in
    *" $step "*) ;;
    *)
      echo "Unknown step: $step" >&2
      echo >&2
      usage >&2
      exit 1
      ;;
  esac
done

if [ "$interactive" -eq 1 ]; then
  for step in "$@"; do
    case "$step" in
      brew) choose_packages BREWFILE_CORE ~/dotfiles/brew/Brewfile.core "command line tools" ;;
      apps) choose_packages BREWFILE ~/dotfiles/brew/Brewfile "applications" ;;
    esac
  done
fi

acquire_lock

# ssh.sh copies its config by relative path, so every step runs from the repo
# rather than from wherever you happened to launch this
cd ~/dotfiles

for step in "$@"; do
  if ! run_step "$step"; then
    echo
    echo "FAILED on the $step step. Nothing after it ran."
    echo "Fix it, then pick up where it stopped: install.sh $step"
    exit 1
  fi
done

echo
echo "Done. Restart your computer to pick up everything."
