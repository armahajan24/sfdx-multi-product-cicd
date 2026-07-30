# invert_diff.awk — flip the direction of a unified diff.
#
# Six lines that turn "the org differs from my branch" into "my deploy will
# change the org", which is the sentence a reviewer actually needs.
#
# Context:
#   dev-tools/report-diff retrieves live org metadata directly over the working
#   tree. Git therefore sees the org as the *new* state and the branch as the
#   *old* one, so a raw `git diff` reads backwards: additions in your branch
#   appear as deletions.
#
#   Swapping the leading +/- on content lines reorients it. Headers (---, +++,
#   @@) are passed through untouched, so the output is still a valid unified
#   diff that a syntax highlighter or `git apply --check` will accept.
#
# Usage:
#   git diff --ignore-space-change > diff-full-inverted.txt
#   awk -f invert_diff.awk diff-full-inverted.txt > diff-full.txt
#
# Both files are kept as artifacts. The inverted one is the readable version;
# the raw one is there for anyone who wants to verify this transformation
# rather than trust it.
#
# Note the ordering: the ^--- and ^+++ header rules must come before the
# ^- and ^+ content rules, or file headers get mangled into content lines.

/^---/    { print; next }                    # old-file header
/^\+\+\+/ { print; next }                    # new-file header
/^@@/     { print; next }                    # hunk header
/^-/      { sub(/^-/, "+"); print; next }    # org-only line  -> deploy adds it
/^\+/     { sub(/^\+/, "-"); print; next }   # branch-only    -> deploy removes it
          { print }                          # context, "\ No newline", etc.
