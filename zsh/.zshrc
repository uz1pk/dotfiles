# ----------------------------
# Oh my ZSH config
# ----------------------------

export ZSH="$HOME/.oh-my-zsh"

ZSH_THEME="robbyrussell"

zstyle ':omz:update' mode auto      # update automatically without asking

# Uncomment the following line if pasting URLs and other text is messed up.
# DISABLE_MAGIC_FUNCTIONS="true"

# Uncomment the following line to display red dots whilst waiting for completion.
# You can also set it to another string to have that shown instead of the default red dots.
# e.g. COMPLETION_WAITING_DOTS="%F{yellow}waiting...%f"
# Caution: this setting can cause issues with multiline prompts in zsh < 5.7.1 (see #5765)
COMPLETION_WAITING_DOTS="true"

# Uncomment the following line if you want to disable marking untracked files
# under VCS as dirty. This makes repository status check for large repositories
# much, much faster.
DISABLE_UNTRACKED_FILES_DIRTY="true"

# Which plugins would you like to load?
# Standard plugins can be found in $ZSH/plugins/
# Custom plugins may be added to $ZSH_CUSTOM/plugins/
# Example format: plugins=(rails git textmate ruby lighthouse)
# Add wisely, as too many plugins slow down shell startup.
plugins=(git zsh-autosuggestions zsh-syntax-highlighting z)

source $ZSH/oh-my-zsh.sh

# ----------------------------
# NVM Setup
# ----------------------------

export NVM_DIR="$HOME/.nvm"
[ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"  # This loads nvm
[ -s "$NVM_DIR/bash_completion" ] && \. "$NVM_DIR/bash_completion"  # This loads nvm bash_completion

# ----------------------------
# Aliases
# ----------------------------

alias python='python3'

alias c="claude --dangerously-skip-permissions"

_reviewers_edit() {
  local method=$1; shift
  local -a reviewers assignees
  local arg link host repo num rc=0
  for arg in "$@"; do
    if [[ $arg == http*://* ]]; then
      [[ -n $link ]] && { echo "Only one PR link allowed" >&2; return 1; }
      link=$arg
    else
      reviewers+=(-f "reviewers[]=$arg")
      assignees+=(-f "assignees[]=$arg")
    fi
  done
  (( $#reviewers )) || { echo "Usage: rvadd|rvrm [pr-link] <github-user>..." >&2; return 1; }
  [[ -n $link ]] || link=$(gh pr view --json url --jq .url) || return 1
  if [[ ! $link =~ '^https?://([^/]+)/([^/]+/[^/]+)/pull/([0-9]+)' ]]; then
    echo "Not a PR link: $link" >&2
    return 1
  fi
  host=$match[1] repo=$match[2] num=$match[3]
  gh api --silent --hostname $host -X $method repos/$repo/pulls/$num/requested_reviewers "${reviewers[@]}" || rc=1
  gh api --silent --hostname $host -X $method repos/$repo/issues/$num/assignees "${assignees[@]}" || rc=1
  (( rc )) || print -r -- $link
  return $rc
}
rvadd() { _reviewers_edit POST "$@"; }
rvrm()  { _reviewers_edit DELETE "$@"; }

alias gw="./gradlew"

typeset -g BRANCH_PREFIX=uz/
branch() {
  if (( $# != 1 )); then
    print -u2 'Usage: branch <name>'
    return 1
  fi
  git checkout -b "${BRANCH_PREFIX-$USER/}$1"
}

alias broom="git add . && git commit -m ':broom:' && git push"
alias b=broom
alias glist="git branch -l"
gdl() {
  emulate -L zsh -o extended_glob
  local default
  local -a names ages kinds gones folders
  default=${$(git symbolic-ref --quiet refs/remotes/origin/HEAD 2>/dev/null)#refs/remotes/origin/}
  : ${default:=main}
  if [[ $1 == (-h|--help) ]]; then
    _gdl_usage
  elif (( $# )); then
    _gdl_delete "$@"
  elif [[ -t 0 && -t 1 ]]; then
    _gdl_menu
  else
    _gdl_usage >&2
    _gdl_load && _gdl_list >&2
    return 1
  fi
}

_gdl_usage() {
  print -r -- 'Usage: gdl <branch>...  force-delete local branches, without a prompt'
  print -r -- '       gdl              pick branches to delete from a menu (needs a terminal)'
}

_gdl_delete() {
  local b rc=0
  local -a keep
  for b in "$@"; do
    if [[ $b == "$default" ]]; then
      print -ru2 -- "gdl: not deleting $b, the default branch"
      rc=1
    else
      keep+=("$b")
    fi
  done
  (( $#keep )) || return $rc
  git branch -D "${keep[@]}" || rc=1
  return $rc
}

_gdl_load() {
  local out line
  local -a f
  out=$(git for-each-ref --sort=-committerdate \
    --format='%(HEAD)%09%(refname:lstrip=2)%09%(committerdate:relative)%09%(upstream:track)%09%(worktreepath)' \
    refs/heads) || return
  names=() ages=() kinds=() gones=() folders=()
  for line in ${(f)out}; do
    f=("${(@ps:\t:)line}")
    names+=("$f[2]")
    ages+=("$f[3]")
    if [[ $f[4] == '[gone]' ]]; then gones+=(gone); else gones+=(''); fi
    folders+=("${f[5]:t}")
    if [[ $f[1] == '*' ]]; then
      kinds+=(current)
    elif [[ -n $f[5] ]]; then
      kinds+=(worktree)
    elif [[ $f[2] == "$default" ]]; then
      kinds+=(default)
    else
      kinds+=(other)
    fi
  done
}

_gdl_widths() {
  local i
  nw=0 aw=0
  for i in {1..$#names}; do
    (( ${#names[i]} > nw )) && nw=${#names[i]}
    (( ${#ages[i]} > aw )) && aw=${#ages[i]}
  done
}

_gdl_list() {
  local i nw aw tags line
  (( $#names )) || { print -r -- 'No local branches'; return; }
  _gdl_widths
  print -r -- ''
  print -r -- 'Local branches, newest first:'
  for i in {1..$#names}; do
    tags=${kinds[i]:#other}
    [[ $kinds[i] == worktree ]] && tags+=" $folders[i]"
    [[ -n $gones[i] ]] && tags+=" gone"
    line="  ${(r:nw:)names[i]}  ${(r:aw:)ages[i]}  ${tags# }"
    print -r -- "${line%%[[:space:]]##}"
  done
}

_gdl_menu() {
  local cur=1 top=1 drawn=0 key i
  local -a sel targets
  _gdl_load || return
  (( $#names )) || { print -r -- 'No local branches'; return; }
  print -n $'\e[?25l\e[?7l'
  {
    while true; do
      _gdl_draw
      _gdl_key
      case $key in
        (up) (( cur > 1 )) && (( cur-- )) ;;
        (down) (( cur < $#names )) && (( cur++ )) ;;
        (shift-up|shift-down)
          _gdl_pick $cur
          if [[ $key == shift-up ]]; then
            (( cur > 1 )) && (( cur-- ))
          else
            (( cur < $#names )) && (( cur++ ))
          fi
          _gdl_pick $cur ;;
        (space)
          if [[ -n $sel[cur] ]]; then sel[cur]=''; else _gdl_pick $cur; fi ;;
        (x)
          targets=()
          for i in {1..$#names}; do
            [[ -n $sel[i] ]] && targets+=("$names[i]")
          done
          if (( ! $#targets )) && [[ $kinds[cur] == other ]]; then
            targets=("$names[cur]")
          fi
          (( $#targets )) || continue
          _gdl_erase
          print -n $'\e[?7h\e[?25h'
          if _gdl_confirm; then
            _gdl_delete "${targets[@]}"
            _gdl_load || return
            (( $#names )) || return 0
            (( cur > $#names )) && cur=$#names
            sel=()
          fi
          print
          print -n $'\e[?25l\e[?7l' ;;
        (esc)
          if (( ${sel[(I)1]} )); then
            sel=()
          else
            _gdl_erase
            break
          fi ;;
      esac
    done
  } always {
    print -n $'\e[?7h\e[?25h'
  }
}

_gdl_pick() {
  [[ $kinds[$1] == other ]] && sel[$1]=1
}

_gdl_key() {
  local c seq
  read -rsk1 c
  case $c in
    ($'\e')
      if ! read -rsk1 -t 0.05 c; then
        key=esc
        return
      fi
      seq=
      if [[ $c == ('['|O) ]]; then
        while read -rsk1 -t 0.05 c; do
          seq+=$c
          [[ $c == [@-~] ]] && break
        done
      fi
      case $seq in
        (A) key=up ;;
        (B) key=down ;;
        ('1;2A') key=shift-up ;;
        ('1;2B') key=shift-down ;;
        (*) key=other ;;
      esac ;;
    (' ') key=space ;;
    (x) key=x ;;
    (*) key=other ;;
  esac
}

_gdl_confirm() {
  local ans question
  if (( $#targets == 1 )); then
    question="Delete $targets[1]?"
  else
    question="Delete ${#targets} branches (${(j:, :)targets})?"
  fi
  print -rn -- $'\e[33m'"$question [Y/n]"$'\e[0m '
  read -rsk1 ans
  if [[ $ans == ($'\n'|$'\r'|y|Y) ]]; then
    print -r -- y
    return 0
  fi
  print -r -- n
  print -r -- $'\e[33mCancelled\e[0m'
  return 1
}

_gdl_erase() {
  (( drawn )) && print -rn -- $'\e['"$drawn"$'A\r\e[J'
  drawn=0
}

_gdl_draw() {
  local -a out
  local i nw aw rows last ptr mark tags line
  local r=$'\e[0m' g=$'\e[38;5;242m' b=$'\e[1m'
  _gdl_widths
  rows=$(( ${LINES:-24} - 6 ))
  (( rows < 3 )) && rows=3
  (( cur < top )) && top=$cur
  (( cur >= top + rows )) && top=$(( cur - rows + 1 ))
  last=$(( top + rows - 1 ))
  (( last > $#names )) && last=$#names
  out=(
    $'\e[1;36m🌿 Git Branches'$r
    $'\e[32m●'"$g current  "$'\e[35m◆'"$g worktree  "$'\e[33m★'"$g default  ○ other$r"
    "$g↑/↓: navigate  Shift+↑/↓: select  Space: toggle selection  x: delete  Esc: deselect/exit$r"
    ''
  )
  for i in {$top..$last}; do
    ptr=' '
    (( i == cur )) && ptr='❯'
    tags=$gones[i]
    [[ $kinds[i] == worktree ]] && tags+=" $folders[i]"
    tags=${tags# }
    if [[ -n $sel[i] ]]; then
      line="$ptr ○ ${(r:nw:)names[i]}  ${(r:aw:)ages[i]}  $tags"
      out+=($'\e[43;30m'"${line%%[[:space:]]##}$r")
      continue
    fi
    case $kinds[i] in
      (current) mark=$'\e[32m●'$r ;;
      (worktree) mark=$'\e[35m◆'$r ;;
      (default) mark=$'\e[33m★'$r ;;
      (*) mark="$g○$r" ;;
    esac
    line="${(r:nw:)names[i]}"
    (( i == cur )) && line="$b$ptr$r $mark $b$line$r" || line="$ptr $mark $line"
    line+="  $g${(r:aw:)ages[i]}$r"
    [[ -n $gones[i] ]] && line+=$'  \e[31mgone'$r
    [[ $kinds[i] == worktree ]] && line+="  $g$folders[i]$r"
    out+=("$line")
  done
  (( last < $#names )) && out+=("$g  … $(( $#names - last )) more below$r")
  (( top > 1 )) && out[4]="$g  … $(( top - 1 )) more above$r"
  (( drawn )) && print -rn -- $'\e['"$drawn"$'A'
  print -rn -- $'\r\e[J'
  print -rl -- "${out[@]}"
  drawn=$#out
}
alias gs="git switch"

prbody() {
  (( $# <= 1 )) || { echo "Usage: prbody [pr-link]" >&2; return 1; }
  local -a target=("$@")
  local dir body
  dir=$(mktemp -d -t prbody) || return 1
  {
    body=$(gh pr view "${target[@]}" --json body --jq .body) || return 1
    print -r -- "${body//$'\r'/}" > "$dir/pr-body.md"
    cp "$dir/pr-body.md" "$dir/original.md"
    ${=EDITOR:-code --wait} "$dir/pr-body.md" || { echo "Editor exited with an error; nothing uploaded" >&2; return 1; }
    if cmp -s "$dir/pr-body.md" "$dir/original.md"; then
      echo "No changes; nothing uploaded"
      return 0
    fi
    gh pr edit "${target[@]}" --body-file "$dir/pr-body.md"
  } always {
    rm -rf "$dir"
  }
}

gtrace() {
  if [[ $# -lt 1 ]]; then
    echo "Usage: gtrace <group:artifact> [configuration]" >&2
    echo "  default configuration: runtimeClasspath" >&2
    return 1
  fi
  ./gradlew dependencyInsight --dependency "$1" --configuration "${2:-runtimeClasspath}"
}

# ----------------------------
# Java exports (if I need to change versions)
# ----------------------------

#export JAVA_HOME=/Library/Java/JavaVirtualMachines/zulu-8.jdk/Contents/Home
#export JAVA_HOME=/Library/Java/JavaVirtualMachines/zulu-11.jdk/Contents/Home
#export JAVA_HOME=/Library/Java/JavaVirtualMachines/zulu-15.jdk/Contents/Home
#export JAVA_HOME=/Library/Java/JavaVirtualMachines/zulu-17.jdk/Contents/Home
export JAVA_HOME=/Library/Java/JavaVirtualMachines/zulu-21.jdk/Contents/Home
#export JAVA_HOME=/Library/Java/JavaVirtualMachines/zulu-25.jdk/Contents/Home

# ----------------------------
# Idea commands
# ----------------------------

export PATH="$PATH:$HOME/Library/Application Support/JetBrains/Toolbox/scripts"

# ----------------------------
# Claude Code settings
# ----------------------------

export DISABLE_TELEMETRY=1
export CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1
export NODE_OPTIONS="--max-old-space-size=8192"
export CLAUDE_CODE_DISABLE_EXPERIMENTAL_BETAS=1

export PI_OFFLINE=1

# ----------------------------
# Machine-specific overrides (not tracked)
# ----------------------------

[ -f "$HOME/.zshrc.local" ] && source "$HOME/.zshrc.local"
