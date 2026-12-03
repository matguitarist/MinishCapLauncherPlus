#!/bin/zsh
# Says when a source the recipes pin has moved upstream: the game ports, and gbarecomp from
# GBALauncherKit (~/Developer/GBALauncherKit; its submodules follow its own pins). Silent when nothing moved, or when it already ran in the last
# 12 hours. Run by a Claude Code SessionStart hook; also fine by hand (--now skips the 12 hours).
set -u
repo=${0:A:h:h}
recipe=$repo/Sources/MinishCapLauncherPlusKit/BuildRecipe.swift
stamp=~/Library/Caches/MinishCapLauncherPlus/upstream-check
kit=~/Developer/GBALauncherKit/Sources/GBALauncherKit/BuildRecipe.swift
[[ -f $recipe ]] || exit 0
if [[ ${1:-} != --now && -f $stamp && -n $(find $stamp -mmin -720 2>/dev/null) ]]; then exit 0; fi
mkdir -p ${stamp:h}; touch $stamp

typeset -a lines
for name in MinishCapRecomp gbarecomp recomp-ui; do
  line=$(cat $recipe $kit 2>/dev/null | grep -o "Source(name: \"$name\", repository: URL(string: \"[^\"]*\")!, commit: \"[0-9a-f]*\"" | head -1)
  url=$(print -r -- $line | sed -E 's/.*string: "([^"]*)".*/\1/')
  pin=$(print -r -- $line | sed -E 's/.*commit: "([0-9a-f]*)".*/\1/')
  [[ -n $url && -n $pin ]] || continue
  head=$(GIT_TERMINAL_PROMPT=0 timeout 8 git ls-remote $url HEAD 2>/dev/null | cut -f1)
  [[ -n $head && $head != $pin ]] && lines+=("- $name: pinned ${pin[1,7]}, upstream now ${head[1,7]} ($url/compare/${pin[1,7]}...${head[1,7]})")
done
if (( ${#lines} )); then
  print "Minish Cap Launcher Plus: upstream moved past the recipe's pins. Worth testing a bump:"
  print -l -- $lines
fi
exit 0
