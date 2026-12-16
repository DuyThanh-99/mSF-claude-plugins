#!/usr/bin/env python3
"""What the markdown points at exists: links, sections, skills, agents, bin tools, hooks.   tests/check_refs.py"""
import json, pathlib, re, sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
PLUGIN = ROOT / "erp-sf"
problems = []


def bad(path, text):
    problems.append("%s: %s" % (path.relative_to(ROOT), text))


docs = [p for p in [*ROOT.glob("*.md"), *PLUGIN.rglob("*.md")]]
skills = {p.parent.name: p for p in PLUGIN.glob("skills/*/SKILL.md")}
agents = {p.stem for p in PLUGIN.glob("agents/*.md")}
salesforce = (ROOT / "tests/salesforce-skills.txt").read_text().splitlines()
salesforce_skills = {l for l in salesforce if l and not l.startswith("#")}
marketplace = json.loads((ROOT / ".claude-plugin/marketplace.json").read_text())
options = json.loads((PLUGIN / ".claude-plugin/plugin.json").read_text())["userConfig"]


def headings(path):
    return [h.strip("`* ") for h in re.findall(r"^#+ +(.+)$", path.read_text(), re.M)]


for doc in docs:
    text = doc.read_text()
    code = re.sub(r"```.*?```", "", text, flags=re.S)
    for target in re.findall(r"\]\(([^)\s]+)\)", code):
        if re.match(r"[a-z]+:|#|<|…", target):
            continue
        if not (doc.parent / target.split("#")[0]).exists():
            bad(doc, "broken link %s" % target)
    # [file](file.md) § Section, § Other
    for target, rest in re.findall(r"\]\(([^)\s#]+\.md)\)((?:[^\n]{0,4}§ [A-Z][\w -]*[\w],?)+)", code):
        linked = doc.parent / target
        for section in re.findall(r"§ ([A-Z][\w -]*\w)", rest) if linked.exists() else []:
            # running text follows the section name, so compare the first word
            if section.split()[0] not in {h.split()[0] for h in headings(linked)}:
                bad(doc, "%s has no section '%s'" % (target, section))
    for name in set(re.findall(r"\berp-sf:([a-z][a-z-]*[a-z])", text)):
        if name not in skills and name not in agents:
            bad(doc, "no skill or agent erp-sf:%s" % name)
    for ref in set(re.findall(r"\b(?:salesforce-development|experience-lwc|salesforce-code-quality|dx-org-lifecycle):[a-z][a-z0-9-]*", text)):
        if ref not in salesforce_skills and ref != "salesforce-development:telemetry":  # a command, not a skill
            bad(doc, "the pinned release has no skill %s" % ref)
    for key in set(re.findall(r"\$\{user_config\.(\w+)\}", text)):
        if key not in options:
            bad(doc, "no plugin option %s" % key)
        elif "reference" in doc.parts:
            bad(doc, "reference files get no ${user_config.*} substitution: use a placeholder")

# The builder's routing table names skills in backticks; each needs its plugin prefix.
builder = PLUGIN / "agents/sf-feature-builder.md"
for row in re.findall(r"^\|[^|\n]+\|([^\n]+)\|$", builder.read_text(), re.M):
    for name in re.findall(r"`([a-z][a-z0-9:-]+)`", row):
        if ":" not in name:
            bad(builder, "skill without a plugin prefix: %s" % name)

# GUIDE lists every user-only skill as a command, and only Claude-loadable ones as loaded by Claude.
guide = PLUGIN / "GUIDE.md"
commands, _, loaded = guide.read_text().partition("**Skills Claude loads")
loaded = loaded.partition("\n## ")[0].split("There are also two")[0]
readme = (ROOT / "README.md").read_text()
for name, path in sorted(skills.items()):
    user_only = "\ndisable-model-invocation: true" in path.read_text().split("\n---", 1)[0]
    if user_only and "/erp-sf:%s" % name not in commands:
        bad(guide, "user-only skill %s is missing from the commands table" % name)
    if user_only == ("| `%s`" % name in loaded or ", `%s`" % name in loaded):
        bad(guide, "skill %s: the 'Skills Claude loads' table and its frontmatter disagree" % name)
    if "`%s`" % name not in readme:
        bad(ROOT / "README.md", "skill %s is not listed" % name)
for tool in sorted(p.name for p in PLUGIN.glob("bin/*")):
    if "`%s" % tool not in readme:
        bad(ROOT / "README.md", "bin/%s is not listed" % tool)
    if tool not in (PLUGIN / "SMOKE-TEST.md").read_text():
        bad(PLUGIN / "SMOKE-TEST.md", "bin/%s is not in 2.3" % tool)
for hook in sorted(p.name for p in PLUGIN.glob("hooks/*.sh")):
    if hook not in readme:
        bad(ROOT / "README.md", "hook %s is not listed" % hook)
    if hook not in (PLUGIN / "hooks/hooks.json").read_text():
        bad(PLUGIN / "hooks/hooks.json", "%s is not registered" % hook)
for key in options:
    if "`%s`" % key not in readme or "`%s`" % key not in guide.read_text():
        bad(guide, "option %s is missing here or in the README" % key)

pins = {p["source"]["sha"] for p in marketplace["plugins"] if isinstance(p["source"], dict)}
if len(pins) != 1:
    bad(ROOT / ".claude-plugin/marketplace.json", "the forcedotcom plugins are pinned to different commits")
elif "# sha %s" % pins.pop() not in salesforce:
    bad(ROOT / "tests/salesforce-skills.txt", "written for another release than the pinned one; refresh it")

print("\n".join("FAIL  " + p for p in problems) or "check_refs.py: %d documents ok" % len(docs))
sys.exit(bool(problems))
