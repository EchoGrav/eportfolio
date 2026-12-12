#!/usr/bin/env bash
set -u

required=(python python-charset-normalizer python-pillow python-pypdf python-reportlab)
script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
check_script="$script_dir/check_dependencies.py"
missing=()

is_required() {
  local candidate=$1
  local package
  for package in "${required[@]}"; do
    if [[ $candidate == "$package" ]]; then
      return 0
    fi
  done
  return 1
}

if command -v python3 >/dev/null 2>&1 && [[ -f $check_script ]]; then
  if checked=$(python3 "$check_script" 2>/dev/null); then
    while IFS= read -r package; do
      [[ -z $package ]] && continue
      if is_required "$package"; then
        missing+=("$package")
      fi
    done <<< "$checked"
  else
    missing=("${required[@]}")
  fi
else
  missing=("${required[@]}")
fi

printf 'ePortfolio dependency installation\n'
printf '==================================\n\n'

if (( ${#missing[@]} == 0 )); then
  printf 'All dependencies are already installed.\n'
  printf '\nPress Enter to close this window...'
  read -r _
  exit 0
fi

pacman_path=/usr/bin/pacman
pkexec_path=/usr/bin/pkexec
if [[ ! -x $pacman_path ]]; then
  printf 'Error: %s was not found.\n' "$pacman_path"
  printf '\nPress Enter to close this window...'
  read -r _
  exit 1
fi

if [[ ! -x $pkexec_path ]]; then
  printf 'Error: %s was not found, so Omarchy cannot show its password dialog.\n' "$pkexec_path"
  printf '\nPress Enter to close this window...'
  read -r _
  exit 1
fi

printf 'Missing packages:\n'
for package in "${missing[@]}"; do
  printf '  - %s\n' "$package"
done

printf '\nFull command (Omarchy will ask for your password before running it):\n'
printf '  %s %s -S --needed --noconfirm %s\n\n' "$pkexec_path" "$pacman_path" "${missing[*]}"
printf 'The full pacman output will be shown below.\n\n'

"$pkexec_path" "$pacman_path" -S --needed --noconfirm "${missing[@]}"
status=$?

printf '\nExit status: %s\n' "$status"
if (( status == 0 )); then
  if command -v python3 >/dev/null 2>&1 && [[ -f $check_script ]]; then
    remaining=$(python3 "$check_script" 2>/dev/null || true)
    if [[ -z $remaining ]]; then
      printf 'All dependencies are installed. The panel will refresh automatically.\n'
    else
      printf 'Still missing after installation:\n%s\n' "$remaining"
    fi
  else
    printf 'Installation finished. Reopen the panel to run the dependency check again.\n'
  fi
else
  printf 'Installation did not complete. Review the pacman output above.\n'
fi

printf '\nPress Enter to close this window...'
read -r _
exit "$status"
