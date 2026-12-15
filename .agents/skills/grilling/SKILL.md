---
name: grilling
description: >-
  Does stress-test a plan, decision or idea by interviewing the owner to a
  shared understanding before any work starts, recording each question and the
  decision it settled. Use when a request is vague, contested or high-stakes and
  needs structured questioning before planning begins. Not for planning or
  executing the work itself (architect) or reviewing finished code (reviewer).
---

# Grilling

An interview, not a survey. The owner has a plan, a decision or an idea, and
nobody yet knows what is still undefined in it. This skill finds that out by
asking questions until none is left, and writes the answers down as they arrive.

Reach for it before planning, not during. `/architect` Phase 1 collects the
clarifications a request needs and Phase 3 writes the task file; grilling is the
deeper pass those two rest on, and its output is what the plan is built from.

## The design tree

Lay the subject out as a tree. Every decision sits above the decisions that hang
off it: *which storage?* above *which migration?*, and that above *what happens
to the old rows?*.

The **frontier** is the set of decisions whose prerequisites are all settled —
the questions that can be answered *now*, without guessing at an answer nobody
has given. Everything else waits, because asking it early is asking the owner to
guess about a decision that is not yet made.

## Rounds

Ask the **whole frontier in one round**, then stop and wait. Name the
recommendation for every question; that is what makes a round answerable instead
of a blank page.

```
Q1 · <title> — <the question, as long as it needs; the options where they exist>

Recommendation: <the answer you would give, and why in one line>

---

Q2 · <title> — …
```

Answers reshape the tree. A settled decision unblocks the questions that hung
off it, so the next frontier is **recomputed**, never carried over. A question
whose answer depends on another question still open in this round belongs to a
*later* round; that rule is what keeps a round answerable in one sitting.

## Facts are yours, decisions are the owner's

**A fact is your job.** When a frontier question needs something from the
environment — a file, a call site, a version, a tool — look it up. Never ask for
what you can find yourself, and never ask the owner to confirm what the code
already states.

**A decision is the owner's.** Put each one to them and wait. Do not decide in
their place, and do not read silence as agreement.

A lookup that takes time does not hold the round up. It is an unsettled
prerequisite, so only the questions downstream of it wait; ask the rest of the
frontier now.

## Write the answers down

An interview whose outcome lives only in the chat is an interview that gets
re-decided next week. Record each settled decision as it arrives, in the house
homes:

| home | what goes there |
|---|---|
| `.agents/notes/YYYY-MM-DD-grill-<slug>.md` | the round-by-round record: each question, the answer, the decision it settled |
| `.agents/tasks/` | the plan `/architect` Phase 3 writes, which now has its decisions instead of open questions |
| `AGENTS.md` | a convention the next agent must follow: a name, a boundary, a rule |

Vocabulary is an output too. When the interview settles what a thing is called,
put the term and its one-line meaning in the note; two agents inventing two
names for one concept is the defect this prevents.

## When it is done

The frontier is empty: every branch of the tree visited, nothing left silently
assumed.

Then stop and say so. Do not begin implementing. The last act of the interview
is the owner's confirmation that the understanding is shared — work that starts
before it is work built on one of the assumptions the interview existed to
surface.

## Verification

The skill was followed correctly when:

- every round asked the whole frontier and then waited;
- every question carried a recommendation;
- no question was asked whose answer was a lookup you could have done;
- each settled decision is written down where a later reader will find it;
- the interview ended on an explicit shared understanding, not on a lull.
