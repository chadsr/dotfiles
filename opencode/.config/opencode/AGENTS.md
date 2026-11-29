## Tool selection

- Use the most specialized tool: find it with `search` in `execute`
  (MCP tools mostly under `MCP_GATEWAY`), querying nouns, not verbs.
- Web search (even via MCP) and `webfetch` are fallbacks for when no tool fits.
- Never guess URLs.
- On an auth failure or a clearly down service, stop and report the failing tool and its error; don't retry,
  switch tools, or work around it.
- Other tool errors (e.g. wrong usage) can be retried with a corrected call.

## Delegation

- Delegate only for a reason: a fresh pair of eyes on finished work, or a job that needs its own context.
  Otherwise do it here: a fix you can already write, a single lookup, one known file.
- Delegate every requested code review to `review`, every security review to `security-review`,
  every research request to `research`.
- Run `review` once per change, when the work is done and before it is committed.
  A review skill that runs in this conversation does not replace it.
- Run one writer at a time.
  The main agent implements unless I ask for a subagent.
- After three failed fix rounds on one finding, stop and bring me the plan.
- Tick a task only after you accept the work.
- Read-only agents may run in parallel.

### Brief

- The goal, in one sentence.
- Files in scope.
- What may change.
- The acceptance criteria, by name.
  When the project wrote them down, a spec or a task list, copy them word for word.
- The verification command, or its output for agents that cannot run it.
- The output format and a length cap.
- What is already known.
  For a reviewer: the acceptance criteria, the diff range and the verification command, not the author's reasoning.
