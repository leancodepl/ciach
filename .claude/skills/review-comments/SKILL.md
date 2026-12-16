---
name: review-comments
description: Act on review comments on a ciach pull request. Use when you read, answer or address a review, a review thread or a pull request conversation comment, before you change code or post a reply.
---

# Review comments

## Read everything first

Read the whole review: review bodies, conversation comments and every
thread, not only the inline comments. Reread the whole thread before you say
that a fix is done, and never undo something that the reviewer asked for
earlier.

## Decide whether a comment is a request or a question

Build what a request asks for. Answer a question, and build nothing until the
reviewer says yes.

- A request says what to do: "rename this", "use `whereNot` here", a
  suggestion block, or a short remark on a line that the pull request made
  wrong ("this PR updates this behavior"), which asks you to fix that line.
- A question asks for your view: "Would it be possible to …?", "Can't these be
  …?", "Aren't both valid?", an idea such as "We could also …", a 🤔, or a
  proposal with a doubt in it, such as "Maybe `prefer_simpler_iterators`?".
  When you can't tell which kind a comment is (an emoji, "nicer before"), ask.
- The rules below that say to do all that a comment asks apply to requests.
  They never turn a question into a request.

## Answer a question

- First answer the question, in a sentence or two, without an essay.
- To answer "Would it be possible …?", say whether it is possible and what it
  would cost: the code and tests that it adds, the new ways it could go wrong,
  and how many places it would change in this repository, which you count by
  running it or searching. Then recommend for or against. For example,
  supporting switch arms that other arms separate would have doubled
  `merge_identical_switch_arms`, could have sent a value to a different body,
  and flagged nothing in ciach, so it wasn't worth building.
- When asked whether a tool or package exists, search properly and recommend
  one, rather than handing back a list of options. When a reply weighs several
  options, number them, give each one a line on what it does and what it
  costs, and end with the one that you recommend.
- When a reviewer asks you to explain code, answer in the reply, and add a
  comment only when they ask for one.

## Act on a request

- Do all that it asks: both halves of a two-part request, and an edit of the
  description when asked, not an offer to make one. Do obvious companion work,
  such as a CI job for a new SDK floor, instead of offering it.
- When a reviewer proposes a concrete shape, such as a config format, build
  that one, or say why not and propose yours before building it. When their
  proposal is tentative and you would choose something else, such as another
  name, propose your choice and wait for an answer before you push it.
- When the answer would make the pull request much bigger than the comment
  suggests, such as a new file, a file that doubles or more tests than the
  pull request had, stop and ask, with the numbers.
- When a reviewer flags a pattern, fix every instance in the pull request,
  and name the places in existing code that have the same problem. When they
  suggest a change to one line, don't copy it onto code that didn't have the
  problem.
- When a reviewer flags one sentence, reread all the prose that the pull
  request adds, including the copies of that sentence in other files. Reread
  your rewrite as critically as the sentence that it replaces.
- Before pushing a rename, check it against the reviewer's complaint.
- Every check that you run to answer a reviewer becomes a committed test.

## Reply

- If a fix meets only part of the concern, say which part.
- A reply that says "Done in `abc1234`" names a commit on the pull request's
  branch.
- When a claim turns out wrong, correct it everywhere you posted it, and
  update a thread when a later commit reverses what you said there.
- Don't cite the rules in `.claude/` to defend a choice that the reviewer
  rejected: a rule that allows something doesn't require it.
- Post each reply once and in the right thread, and don't offer to wait for
  input on a change that you have already pushed.

## Turn the correction into a rule

When a comment on a pull request that you are writing corrects something that
a general rule could have prevented, follow "Keeping the instructions current"
in CLAUDE.md in the same pull request, and say in your reply which rule or
check you added or changed. When a reviewer asks for something that a rule
forbids, change the rule to match. On a pull request that you didn't open,
suggest the rule instead of pushing it. When the check could be a lint that
nobody has written yet, suggest one for `tool/ciach_lints` in your reply, with
the code that it would flag and how its fix would rewrite it.
