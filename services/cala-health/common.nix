# Checks every machine runs (merged into each ./checks/<machine>.nix).
# A check is a bash body: exit 0 = pass; the last line it prints is shown on the
# dashboard (the reason on failure, a short detail on success).
{lib, ...}: {
  # Bash snippet: pass if every given path is a mounted, answering filesystem.
  mountsCheck = paths: ''
    bad=()
    for p in ${lib.escapeShellArgs paths}; do
      if ! mountpoint -q "$p"; then
        bad+=("$p not mounted")
      elif ! timeout 5 stat -f "$p" >/dev/null 2>&1; then
        bad+=("$p not answering")
      fi
    done
    if [ "''${#bad[@]}" -gt 0 ]; then
      echo "''${bad[*]}"
      exit 1
    fi
    echo "${toString (lib.length paths)} mount(s) OK"
  '';

  # Bash snippet: pass if every given unit is active.
  unitsCheck = units: ''
    bad=()
    for u in ${lib.escapeShellArgs units}; do
      state="$(systemctl is-active "$u" 2>/dev/null)"
      [ "$state" = active ] || bad+=("$u: $state")
    done
    if [ "''${#bad[@]}" -gt 0 ]; then
      echo "not running: ''${bad[*]}"
      exit 1
    fi
    echo "${toString (lib.length units)} service(s) running"
  '';

  # Bash snippet: pass if the newest file matching `pattern` under `dir` is younger
  # than `maxHours`.
  freshFileCheck = {
    dir,
    pattern,
    maxHours,
    what,
  }: ''
    if ! mountpoint -q ${lib.escapeShellArg dir} && [ ! -d ${lib.escapeShellArg dir} ]; then
      echo "${what}: ${dir} is not there"
      exit 1
    fi
    newest="$(timeout 20 find ${lib.escapeShellArg dir} -type f -name ${lib.escapeShellArg pattern} -printf '%T@ %p\n' 2>/dev/null | sort -n | tail -n 1)"
    if [ -z "$newest" ]; then
      echo "${what}: no backup found in ${dir}"
      exit 1
    fi
    age_h=$(( ($(date +%s) - ''${newest%%.*}) / 3600 ))
    if [ "$age_h" -ge ${toString maxHours} ]; then
      echo "${what}: newest backup is ''${age_h}h old (limit ${toString maxHours}h)"
      exit 1
    fi
    echo "${what}: newest backup ''${age_h}h old"
  '';

  # Bash snippet: run several check bodies; pass only if all pass. The message lists
  # the failures, or every detail when all passed.
  allOf = bodies: ''
    ok=(); bad=()
    ${lib.concatMapStrings (body: ''
        out="$( (
        ${body}
        ) 2>&1 )" && rc=0 || rc=$?
        out="$(printf '%s\n' "$out" | sed '/^[[:space:]]*$/d' | tail -n 1)"
        if [ "$rc" -eq 0 ]; then ok+=("$out"); else bad+=("$out"); fi
      '')
      bodies}
    if [ "''${#bad[@]}" -gt 0 ]; then
      (IFS=';'; echo "''${bad[*]}")
      exit 1
    fi
    (IFS=';'; echo "''${ok[*]}")
  '';

  failedUnits = {
    description = "No failed systemd units";
    script = ''
      units="$(systemctl list-units --state=failed --no-legend --plain 2>&1)" \
        || { echo "systemctl did not answer: $units"; exit 1; }
      failed="$(awk '{print $1}' <<<"$units" | tr '\n' ' ')"
      if [ -n "''${failed// /}" ]; then
        echo "failed: $failed"
        exit 1
      fi
      echo "none failed"
    '';
  };
}
