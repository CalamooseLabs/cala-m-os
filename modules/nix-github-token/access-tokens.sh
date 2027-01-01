# cala-access-tokens — merge GitHub token files into one nix.conf line.
#
#   cala-access-tokens [OWNER=]FILE...
#
# Prints `access-tokens = host=token …` on stdout. Each FILE holds what a Proton
# Pass item holds: the whole `access-tokens = …` line, or just a GitHub token.
# With OWNER= in front, a token the file gives for all of github.com is narrowed
# to github.com/OWNER: Nix uses the entry that names the owner for that owner's
# repositories and the plain github.com one for the rest. So two items can live
# side by side, where two plain entries (or two `access-tokens` lines) would
# replace one another. An entry a later FILE names again replaces the earlier one.
#
# A file that is missing, blank or malformed is skipped with a message that
# names the file, never what is in it: one bad line in nix.conf makes EVERY nix
# command fail, echoing the line, token included.
#
# Exits 0 when every file was used, 3 when some were skipped, 1 when none was
# usable (and nothing is printed).

set -f
keys=()
values=()
used=0
skipped=0

skip() {
  echo "cala-access-tokens: skipping $1: $2" >&2
  skipped=$((skipped + 1))
}

add() {
  local i
  for i in "${!keys[@]}"; do
    if [ "${keys[$i]}" = "$1" ]; then
      values[i]=$2
      return 0
    fi
  done
  keys+=("$1")
  values+=("$2")
}

for arg in "$@"; do
  owner=""
  file=$arg
  case "$arg" in
    /*) ;;
    *=*)
      owner=${arg%%=*}
      file=${arg#*=}
      ;;
  esac

  if [ ! -r "$file" ]; then
    skip "$file" "not there"
    continue
  fi
  # First non-blank line, trimmed.
  value=$(tr -d '\r' <"$file" | sed -n '/[^[:space:]]/{s/^[[:space:]]*//;s/[[:space:]]*$//;p;q}')
  case "$value" in
    "")
      skip "$file" "empty"
      continue
      ;;
    github_pat_* | ghp_*) value="github.com=$value" ;;
    access-tokens*) value=$(printf '%s' "$value" | sed -E 's/^access-tokens[[:space:]]*=[[:space:]]*//') ;;
    *)
      skip "$file" "neither an 'access-tokens = host=token' line nor a GitHub token"
      continue
      ;;
  esac
  if ! printf '%s' "$value" | grep -Eq '^[^[:space:]=]+=[^[:space:]]+([[:space:]]+[^[:space:]=]+=[^[:space:]]+)*$'; then
    skip "$file" "not in the form 'access-tokens = host=token'"
    continue
  fi

  read -ra entries <<<"$value"
  for entry in "${entries[@]}"; do
    key=${entry%%=*}
    if [ -n "$owner" ] && [ "$key" = github.com ]; then key="github.com/$owner"; fi
    add "$key" "${entry#*=}"
  done
  used=$((used + 1))
done

if [ "$used" -eq 0 ]; then
  echo "cala-access-tokens: no usable GitHub token." >&2
  exit 1
fi
printf 'access-tokens ='
for i in "${!keys[@]}"; do printf ' %s=%s' "${keys[$i]}" "${values[$i]}"; done
printf '\n'
if [ "$skipped" -gt 0 ]; then exit 3; fi
