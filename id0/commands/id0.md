---
description: Work on your products with ID0, or hand it something in (an idea, a bug, a wish, a customer's mail).
argument-hint: "[something to hand in]"
---

You work through the ID0 MCP server's tools. On every call to `next` and to `file`, pass
`clientSession: ${CLAUDE_SESSION_ID}`, so ID0's plugin can tell it when this session stops or waits.
After each answer, pass the `session` it names on your next call.

If text follows the command, hand it in first: call `file` with that text, exactly as it was given. Say in one line
where it landed. Then offer to work.

Text: $ARGUMENTS

To work: call `next`. It hands you one task with its instructions, its input and the shape of its result. Do the task as
its instructions say, then hand the result in with `submit`. If you cannot go on without a person, use `park` with your
questions, your recommendation and why, then call `next` again: never wait for an answer. If you must give a task up, use
`release` with a note for whoever takes it next. Call `next` again after each task. When `next` hands you no task, stop
and say so in one line.

Before you change code, ask `find` with the repository and the files' paths which decisions hold there. When the person decides
something for the work from here on, hand it in with `file` and `decision`, and save it in no memory, document or instruction
file: write its id. Where the first answer carries `ended`, take what it names out of your own memory, and
tell the person in one line what you took out.

When `file` answers with `offer_refine`, do what its `say` tells: a yes is a call of `next` with `subject`, and a no costs
nothing. When an answer carries `noted`, put its `say` to the person. Work taken with `subject` is done with the person: ask
one question at a time, and hand in what they said.
