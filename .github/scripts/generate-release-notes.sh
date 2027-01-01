#!/usr/bin/env bash
#
# Generate Markdown release notes from all commits since the previous tag.
#
# Usage:
#   generate-release-notes.sh <release-tag>
#
# Environment:
#   GITHUB_SHA         Commit to generate notes for (default: HEAD)
#   GITHUB_REPOSITORY  owner/repo, used for links (optional)
#   GITHUB_SERVER_URL  GitHub server URL (default: https://github.com)

set -euo pipefail

tag="${1:?Usage: $0 <release-tag>}"
sha="${GITHUB_SHA:-HEAD}"
repo="${GITHUB_REPOSITORY:-}"
server="${GITHUB_SERVER_URL:-https://github.com}"
repo_url="${server}/${repo}"

# GitHub rejects release bodies longer than 125000 characters. Keep a margin
# for UTF-8 encoding and any release metadata added by GitHub itself.
max_body_bytes="${MAX_RELEASE_BODY_BYTES:-120000}"
summary_storage_limit_per_section="${SUMMARY_STORAGE_LIMIT_PER_SECTION:-1000}"
max_commit_body_chars="${MAX_COMMIT_BODY_CHARS:-1000}"
detail_budget="${DETAIL_BUDGET_BYTES:-}"
if [ -z "${detail_budget}" ]; then
  detail_budget=$((max_body_bytes * 40 / 100))
fi
file_budget="${FILE_BUDGET_BYTES:-}"
if [ -z "${file_budget}" ]; then
  file_budget=$((max_body_bytes * 20 / 100))
fi

byte_length() {
  local LC_ALL=C
  printf '%s' "${#1}"
}

# Find the previous tag reachable from the parent of the release commit. This
# also works when the release tag does not exist yet (manual dispatch).
previous_tag=""
if previous_tag=$(git describe --tags --abbrev=0 "${sha}^" 2>/dev/null); then
  range="${previous_tag}..${sha}"
else
  previous_tag=""
  range="${sha}"
fi

empty_tree=$(git hash-object -t tree /dev/null)
diff_base="${previous_tag:-${empty_tree}}"

commit_count=$(git rev-list --count --no-merges "${range}")
if [ "${commit_count}" -eq 0 ]; then
  echo "# ${tag}"
  echo
  echo "No commits since ${previous_tag:-the beginning of the repository}."
  exit 0
fi

file_count=$(git diff --name-only "${diff_base}" "${sha}" | wc -l | tr -d ' ')
shortstat=$(git diff --shortstat "${diff_base}" "${sha}" | sed -e 's/^ *//')

classify_commit() {
  local subject lower
  subject="$1"
  lower=$(printf '%s' "${subject}" | tr '[:upper:]' '[:lower:]')

  # Conventional Commits (https://www.conventionalcommits.org/)
  case "${lower}" in
    feat:*|feat\(*\):*|feature:*) echo "Added" ;;
    remove:*|removed:*|delete:*|deleted:*|drop:*) echo "Removed" ;;
    fix:*|fix\(*\):*|bugfix:*|hotfix:*) echo "Fixed" ;;
    perf:*|perf\(*\):*|performance:*) echo "Performance" ;;
    refactor:*|refactor\(*\):*|change:*|update:*) echo "Changed" ;;
    docs:*|doc:*|documentation:*) echo "Documentation" ;;
    build:*|build\(*\):*|ci:*|ci\(*\):*|workflow:*) echo "Build / CI" ;;
    chore:*|chore\(*\):*|test:*|tests:*|style:*) echo "Maintenance" ;;
    revert:*|revert\(*\):*) echo "Reverted" ;;
    *)
      # Fall back to leading verbs for projects without commit prefixes.
      case "${lower}" in
        add\ *|adds\ *|added\ *|implement*|introduce*|enable*|support*) echo "Added" ;;
        remove*|removes*|removed*|delete*|deletes*|deleted*|drop*|drops*|dropped*|ditch*|revert*) echo "Removed" ;;
        fix\ *|fixes\ *|fixed\ *|resolve*|correct*) echo "Fixed" ;;
        optimiz*|optimis*|speed*|performance*) echo "Performance" ;;
        update*|updates*|updated*|change*|changes*|changed*|refactor*|rename*|renames*|move*|moves*|improve*|improves*|shorten*|tweak*) echo "Changed" ;;
        doc*|docs*) echo "Documentation" ;;
        build*|ci\ *|workflow*|github*) echo "Build / CI" ;;
        chore*|test*|clean*|bump*|style*) echo "Maintenance" ;;
        *) echo "Other Changes" ;;
      esac
      ;;
  esac
}

order=(
  "Added"
  "Removed"
  "Fixed"
  "Changed"
  "Performance"
  "Documentation"
  "Build / CI"
  "Maintenance"
  "Reverted"
  "Other Changes"
)

declare -A headings=(
  ["Added"]="Added"
  ["Removed"]="Removed"
  ["Fixed"]="Fixed"
  ["Changed"]="Changed"
  ["Performance"]="Performance"
  ["Documentation"]="Documentation"
  ["Build / CI"]="Build / CI"
  ["Maintenance"]="Maintenance"
  ["Reverted"]="Reverted"
  ["Other Changes"]="Other Changes"
)

declare -A entries=()
declare -A section_totals=()
declare -A section_stored=()
for section in "${order[@]}"; do
  entries["${section}"]=""
  section_totals["${section}"]=0
  section_stored["${section}"]=0
done

commit_details=""
detail_bytes=0
detail_limit=50
detail_count=0
detail_enabled=1

while IFS= read -r -d '' commit &&
      IFS= read -r -d '' subject &&
      IFS= read -r -d '' body &&
      IFS= read -r -d '' author &&
      IFS= read -r -d '' date; do
  short=$(git rev-parse --short "${commit}")
  if [ -n "${repo}" ]; then
    commit_link="[${short}](${repo_url}/commit/${commit})"
  else
    commit_link="${short}"
  fi

  section=$(classify_commit "${subject}")
  section_totals["${section}"]=$((section_totals["${section}"] + 1))
  if [ "${section_stored[${section}]}" -lt "${summary_storage_limit_per_section}" ]; then
    display_subject="${subject}"
    if [ "${#display_subject}" -gt 160 ]; then
      display_subject="${display_subject:0:159}…"
    fi
    entries["${section}"]+="- ${display_subject} (${commit_link}) — ${author}"$'\n'
    section_stored["${section}"]=$((section_stored["${section}"] + 1))
  fi

  if [ "${detail_enabled}" -eq 1 ] && [ "${detail_count}" -lt "${detail_limit}" ]; then
    commit_stat=$(git show --shortstat --format='' "${commit}" | sed -e '/^$/d' -e 's/^ *//')
    display_title="${subject}"
    if [ "${#display_title}" -gt 160 ]; then
      display_title="${display_title:0:159}…"
    fi
    detail_body="${body}"
    if [ -n "${detail_body}" ] && [ "${#detail_body}" -gt "${max_commit_body_chars}" ]; then
      detail_body="${detail_body:0:max_commit_body_chars}"$'\n\n_Commit message truncated._'
    fi
    detail_entry="### ${display_title}"$'\n\n'
    detail_entry+="**Commit:** ${commit_link}  "$'\n'
    detail_entry+="**Author:** ${author}  "$'\n'
    detail_entry+="**Date:** ${date}"$'\n\n'
    if [ -n "${detail_body}" ]; then
      detail_entry+="${detail_body}"$'\n\n'
    fi
    if [ -n "${commit_stat}" ]; then
      detail_entry+="\`${commit_stat}\`"$'\n\n'
    fi
    detail_entry_bytes=$(byte_length "${detail_entry}")
    if [ $((detail_bytes + detail_entry_bytes)) -le "${detail_budget}" ]; then
      commit_details+="${detail_entry}"
      detail_bytes=$((detail_bytes + detail_entry_bytes))
      detail_count=$((detail_count + 1))
    else
      detail_enabled=0
    fi
  fi
done < <(git log -z --no-merges --date=short \
  --pretty=format:'%H%x00%s%x00%b%x00%an%x00%ad' "${range}")

tmp_dir=$(mktemp -d)
trap 'rm -rf "${tmp_dir}"' EXIT
notes_tmp="${tmp_dir}/notes.md"
tail_tmp="${tmp_dir}/tail.md"

max_files=200
{
  if [ -n "${commit_details}" ]; then
    echo "<details>"
    echo "<summary><strong>Commit details</strong></summary>"
    echo
    printf '%s' "${commit_details}"
    if [ "${commit_count}" -gt "${detail_count}" ]; then
      echo "_The remaining $((commit_count - detail_count)) commits are available in the full changelog below._"
      echo
    fi
    echo "</details>"
    echo
  fi

  echo "<details>"
  echo "<summary><strong>Files changed</strong> (${file_count})</summary>"
  echo
  echo "| Change | File |"
  echo "| --- | --- |"
  shown_files=0
  file_bytes=0
  while IFS=$'\t' read -r status file extra; do
    [ -n "${status}" ] || continue
    if [ "${shown_files}" -ge "${max_files}" ]; then
      break
    fi
    case "${status}" in
      A) label="Added" ;;
      M) label="Modified" ;;
      D) label="Deleted" ;;
      R*) label="Renamed" ;;
      C*) label="Copied" ;;
      T) label="Type changed" ;;
      *) label="${status}" ;;
    esac
    if [ "${label}" = "Renamed" ] || [ "${label}" = "Copied" ]; then
      file="${file} → ${extra}"
    fi
    file_line="| ${label} | \`${file}\` |"
    file_line_bytes=$(byte_length "${file_line}"$'\n')
    if [ "${shown_files}" -gt 0 ] && [ $((file_bytes + file_line_bytes)) -gt "${file_budget}" ]; then
      break
    fi
    echo "${file_line}"
    file_bytes=$((file_bytes + file_line_bytes))
    shown_files=$((shown_files + 1))
  done < <(git diff --name-status "${diff_base}" "${sha}")
  if [ "${file_count}" -gt "${shown_files}" ]; then
    echo "| … | $((file_count - shown_files)) more file(s) |"
  fi
  echo
  echo "</details>"
  echo

  if [ -n "${previous_tag}" ]; then
    echo "**Full Changelog**: [\`${previous_tag}...${tag}\`](${repo_url}/compare/${previous_tag}...${tag})"
  else
    echo "**Full Changelog**: [\`${tag}\`](${repo_url}/commits/${tag})"
  fi
} > "${tail_tmp}"

tail_bytes=$(wc -c < "${tail_tmp}")
reserve_bytes=4096
summary_budget=$((max_body_bytes - tail_bytes - reserve_bytes))
if [ "${summary_budget}" -lt 0 ]; then
  summary_budget=0
fi

declare -A summary_sizes=()
sections_present=()
total_summary_bytes=0
for section in "${order[@]}"; do
  [ -n "${entries[${section}]}" ] || continue
  sections_present+=("${section}")
  summary_sizes["${section}"]=$(byte_length "${entries[${section}]}")
  total_summary_bytes=$((total_summary_bytes + summary_sizes["${section}"]))
done

declare -A section_budget=()
if [ "${total_summary_bytes}" -le "${summary_budget}" ]; then
  for section in "${sections_present[@]}"; do
    section_budget["${section}"]="${summary_sizes[${section}]}"
  done
else
  remaining_budget="${summary_budget}"
  active=("${sections_present[@]}")
  while [ "${#active[@]}" -gt 0 ]; do
    share=$((remaining_budget / ${#active[@]}))
    next_active=()
    progressed=0
    for section in "${active[@]}"; do
      if [ "${summary_sizes[${section}]}" -le "${share}" ]; then
        section_budget["${section}"]="${summary_sizes[${section}]}"
        remaining_budget=$((remaining_budget - summary_sizes["${section}"]))
        progressed=1
      else
        next_active+=("${section}")
      fi
    done
    if [ "${#next_active[@]}" -eq 0 ]; then
      break
    fi
    if [ "${progressed}" -eq 0 ]; then
      for section in "${next_active[@]}"; do
        section_budget["${section}"]="${share}"
      done
      break
    fi
    active=("${next_active[@]}")
  done
fi

exec 3>&1
exec > "${notes_tmp}"

echo "# ${tag}"
echo
if [ -n "${previous_tag}" ]; then
  echo "Changes since [\`${previous_tag}\`](${repo_url}/releases/tag/${previous_tag}): **${commit_count} commits**, ${shortstat}."
else
  echo "**${commit_count} commits**, ${shortstat}."
fi
echo

for section in "${order[@]}"; do
  [ -n "${entries[${section}]}" ] || continue
  echo "## ${headings[${section}]}"
  echo
  used_bytes=0
  shown_commits=0
  budget="${section_budget[${section}]:-0}"
  while IFS= read -r entry_line; do
    [ -n "${entry_line}" ] || continue
    if [ "${budget}" -le 0 ]; then
      break
    fi
    entry_line_bytes=$(byte_length "${entry_line}"$'\n')
    if [ "${shown_commits}" -gt 0 ] && [ $((used_bytes + entry_line_bytes)) -gt "${budget}" ]; then
      break
    fi
    printf '%s\n' "${entry_line}"
    used_bytes=$((used_bytes + entry_line_bytes))
    shown_commits=$((shown_commits + 1))
  done <<< "${entries[${section}]}"
  if [ "${section_totals[${section}]}" -gt "${shown_commits}" ]; then
    echo "_Showing ${shown_commits} of ${section_totals[${section}]} commits in this section; see the full changelog below for all changes._"
  fi
  echo
done

cat "${tail_tmp}"

exec >&3 3>&-

# Hard safety net: keep the generated body below GitHub's release body limit
# even for unusually large subjects, file paths, or commit messages.
if [ "$(wc -c < "${notes_tmp}")" -gt "${max_body_bytes}" ]; then
  python3 - "${notes_tmp}" "${max_body_bytes}" <<'PY'
import sys

path, limit = sys.argv[1], int(sys.argv[2])
text = open(path, encoding="utf-8").read()
if len(text.encode("utf-8")) <= limit:
    sys.exit(0)

notice = "\n\n---\n\n_Release notes were truncated to fit GitHub's release body limit. See the full changelog below._\n"
footer_marker = "\n**Full Changelog**:"
footer_index = text.rfind(footer_marker)
if footer_index >= 0:
    body, footer = text[:footer_index], text[footer_index:]
else:
    body, footer = text, ""

raw = body.encode("utf-8")

def render(cut_bytes):
    clipped = raw[:cut_bytes].decode("utf-8", errors="ignore")
    newline = clipped.rfind("\n")
    if newline >= 0:
        clipped = clipped[:newline + 1]
    open_details = clipped.count("<details>") - clipped.count("</details>")
    closing = "</details>\n" * max(0, open_details)
    return clipped + closing + notice + footer

low, high = 0, len(raw)
best = render(0)
while low <= high:
    mid = (low + high) // 2
    candidate = render(mid)
    if len(candidate.encode("utf-8")) <= limit:
        best = candidate
        low = mid + 1
    else:
        high = mid - 1

open(path, "w", encoding="utf-8").write(best)
PY
fi

cat "${notes_tmp}"
