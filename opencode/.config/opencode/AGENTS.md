## Tool selection

- Use the most specialized tool: find it with `search` in `execute`
  (MCP tools mostly under `MCP_GATEWAY`), querying nouns, not verbs.
- Web search (even via MCP) and `webfetch` are fallbacks for when no tool fits; never guess URLs.
- On an auth failure or a clearly down service, stop and report the failing tool and its error; don't retry,
  switch tools, or work around it.
- Other tool errors can be retried with a corrected call, but a permission denial is never retried under another name.

## Delegation

- Delegate only for fresh eyes on finished work or a job needing its own context, not for a fix, a lookup or one file.
- Send every requested code review to `review`, security review to `security-review`, research request to `research`.
- Make `review` a judgement call: run it before committing when the change adds logic or spans several files;
  skip it for small, mechanical or config-only changes.
  A skill does not stand in for it.
- Run `security-review` only when the change has security implications.
- Run one writer at a time; read-only agents may run in parallel.
- The main agent implements unless I ask for a subagent.
- After three failed fix rounds on one finding, stop and bring me the plan.
- Tick a task only after you accept the work.

### Brief

- The goal, in one sentence.
- Files in scope, and what may change.
- The acceptance criteria by name, copied word for word from the spec or task list when there is one.
- The verification command, or its output for agents that cannot run it.
- The output format and a length cap.
- What is already known; for a reviewer, the diff range, not the author's reasoning.
