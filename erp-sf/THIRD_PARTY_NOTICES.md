The skills grill-with-docs, grilling, domain-modeling, pr, writing-for-agents, to-spec, diagnosing-bugs, tdd, to-tickets, implement and implement-spec and the files
reference/domain.md and reference/issue-tracker.md (from its setup-matt-pocock-skills) are copied from
https://github.com/mattpocock/skills at commit abeeaf95660ba9e8b7c753eb38f441ca707a8823 (copied 2026-11-19; grilling is
the older revision 95249b0b49782349740fd9b8c6ce32b4e59e497a). Changes made here:

- every skill: the agents/ folder is left out
- grill-with-docs, to-spec, to-tickets, implement, implement-spec: call other skills as erp-sf:<skill> and use this
  plugin's local issue tracker (reference/issue-tracker.md)
- reference/domain.md: the names of the skills
- reference/issue-tracker.md: the Status line adds "done"; the Wayfinding operations section is left out
- tdd: the pointer to the codebase-design skill, which isn't included, is removed
- implement: leaves the work uncommitted
- implement-spec: asks for approval before any git work, which the main session does instead of the subagents; adds a
  package placement step; uses the sf-feature-builder agent; closes tickets with Status: done
- pr: starts from the repo's PR template and adds a Package placement section

They are used under this licence:

MIT License

Copyright (c) 2026 Matt Pocock

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.

---

The Summary section of the pr skill (its menu of visuals and placement guidance) is adapted, nearly word for word,
from the show-me skill by Dex Horthy (HumanLayer),
https://github.com/humanlayer/skills/blob/main/plugins/show-me/skills/show-me/SKILL.md
(copied at commit 4d69d20, 2026-11-21), under this licence:

MIT License

Copyright (c) 2026 HumanLayer

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
