#!/usr/bin/env python3
"""Gap-fill loader for the repo's checked-in sample data (scripts/data/data/*.json).

Unlike `sf texei data import` it is idempotent: records already in the org are matched by a natural key
and only the missing ones are created, so it works on an empty org and on a half-loaded one.
Dry-run by default; pass --apply to write. Exits 1 when a record failed or was left without its references.
"""
import argparse, collections, glob, json, os, pathlib, re, subprocess, sys, tempfile

API = "v62.0"
REF_RE = re.compile(r"^[A-Za-z_]+Ref\d+$")
KEY_CANDIDATES = ["MANAERP__Partner_Internal_Id__c", "Email", "Name", "LastName"]
SKIP_TYPES = {"MANAERP__Back_Office_Information__c"}  # org singletons / not needed for local testing
COMPOUND = ("address", "location")  # field types that can't be queried or written as one value
SAMPLE_ACADEMIC_YEAR = "dev_2026"  # the year in the sample data that ACADEMIC_YEAR_PARTNER_ID replaces
SHARED_ACADEMIC_YEAR = "2026 Local Only"
ORG = ""  # set by main()


# ---- org access ---------------------------------------------------------------------------------
def sf(args):
    cmd = ["sf"] + args + ["--target-org", ORG, "--json"]
    out = subprocess.run(cmd, capture_output=True, text=True)
    try:
        r = json.loads(out.stdout, strict=False)
    except Exception:
        raise RuntimeError("sf failed: %s\n%s" % (" ".join(cmd[:6]), out.stdout[:400] + out.stderr[:400]))
    if r.get("status") != 0:
        raise RuntimeError("%s -> %s" % (" ".join(args), r.get("message")))
    return r


def query(q):
    return sf(["data", "query", "--query", q])["result"]["records"]


def describe(t):
    return {f["name"]: f for f in sf(["sobject", "describe", "--sobject", t])["result"]["fields"]}


def create_batch(t, records):
    """composite sobjects create, duplicate rules bypassed; returns [(ok, id_or_error)]"""
    with tempfile.NamedTemporaryFile("w", suffix=".json", delete=False) as f:
        json.dump({"allOrNone": False, "records": [dict(r, attributes={"type": t}) for r in records]}, f)
        path = f.name
    out = subprocess.run(
        ["sf", "api", "request", "rest", "/services/data/%s/composite/sobjects" % API, "--method", "POST",
         "--body", "@" + path, "-H", "Sforce-Duplicate-Rule-Header: allowSave=true", "--target-org", ORG],
        capture_output=True, text=True)
    os.unlink(path)
    try:
        res = json.loads(out.stdout, strict=False)
    except ValueError:
        res = None
    # an error of the whole request (expired session, ...) is not a list with one result per record
    if not isinstance(res, list) or len(res) != len(records) or any("success" not in x for x in res):
        raise RuntimeError("creating %s failed: %s" % (t, (out.stdout + out.stderr)[:400]))
    return [(x.get("success"), x.get("id") or "; ".join(e.get("message", "") for e in x.get("errors", []))) for x in res]


# ---- source files -------------------------------------------------------------------------------
def file_order(f):
    return int(re.match(r"(\d+)-", os.path.basename(f)).group(1))


def load_source(files, remap):
    """{type: [(referenceId, fields)]} in plan order, with the partner ids in `remap` replaced"""
    source = collections.OrderedDict()
    for f in sorted(files, key=file_order):
        with open(f) as fh:
            records = json.load(fh)["records"]
        for r in records:
            t = r["attributes"]["type"]
            fields = {k: v for k, v in r.items() if k != "attributes"}
            new = remap.get((t, fields.get("MANAERP__Partner_Internal_Id__c")))
            if new:
                fields["MANAERP__Partner_Internal_Id__c"] = new
            source.setdefault(t, []).append((r["attributes"]["referenceId"], fields))
    return source


# ---- matching -----------------------------------------------------------------------------------
def norm(v):
    """one spelling for values that the source files and the API write differently"""
    if isinstance(v, bool) or v is None:
        return v
    if isinstance(v, (int, float)):
        return float(v)
    s = str(v).strip()
    try:
        return float(s)
    except ValueError:
        pass
    m = re.match(r"^(\d{4}-\d{2}-\d{2})(T\d{2}:\d{2})?", s)
    return (m.group(1) + (m.group(2) or "")) if m else s


def build(record, described, record_types, resolved):
    """returns (fields, unresolved_ref); fields only include createable columns"""
    out = {}
    for k, v in record.items():
        f = described.get(k)
        if f is None or v is None or not f.get("createable") or f["type"] in COMPOUND:
            continue
        if k == "RecordTypeId":
            v = record_types.get(v, v)
        elif isinstance(v, str) and REF_RE.match(v):
            if v not in resolved:
                return out, v
            v = resolved[v]
        out[k] = v
    return out, None


def find(fields, existing, used, key_field, sig_cols):
    """an unused org row that matches this source record, or None.
    Without a natural key, compare only the fields this record sets: org rows also carry
    defaults (false checkboxes, ...) that the source leaves out."""
    if key_field:
        want = norm(fields.get(key_field))
        return next((row["Id"] for row in existing if row["Id"] not in used and norm(row.get(key_field)) == want), None)
    want = {k: norm(v) for k, v in fields.items() if k in sig_cols and v is not None}
    return next((row["Id"] for row in existing
                 if row["Id"] not in used and all(norm(row.get(k)) == v for k, v in want.items())), None)


# ---- one object ---------------------------------------------------------------------------------
Result = collections.namedtuple("Result", "type source matched created failed unresolved notes")


class Loader:
    def __init__(self, apply):
        self.apply = apply
        self.resolved = {}  # referenceId -> org Id
        self.admin_id = query("SELECT Id FROM User WHERE IsActive=true AND Profile.Name='System Administrator' ORDER BY CreatedDate LIMIT 1")[0]["Id"]
        self.admin_taken = bool(query("SELECT Id FROM Contact WHERE MANAERP__Salesforce_User__c = '%s' LIMIT 1" % self.admin_id))

    def prepare(self, t, batch):
        """collision rules, applied to each batch right before it is created"""
        if t == "MANAERP__Grade__c":
            seqs = {int(float(x["MANAERP__Sequence__c"])) for x in query("SELECT MANAERP__Sequence__c FROM MANAERP__Grade__c WHERE MANAERP__Sequence__c != null")}
            nxt = max(seqs | {0}) + 1
            for _, f in batch:
                s = f.get("MANAERP__Sequence__c")
                if s is None or int(float(s)) in seqs or int(float(s)) > 999:
                    f["MANAERP__Sequence__c"] = nxt; nxt += 1
                seqs.add(int(float(f["MANAERP__Sequence__c"])))
        if t == "MANAERP__Academic_Year__c":
            has_current = bool(query("SELECT Id FROM MANAERP__Academic_Year__c WHERE MANAERP__Current_Academic_Year__c = true LIMIT 1"))
            for _, f in batch:
                if has_current:
                    f["MANAERP__Current_Academic_Year__c"] = False
                has_current = has_current or bool(f.get("MANAERP__Current_Academic_Year__c"))
        if t == "Contact":
            for _, f in batch:
                if f.get("MANAERP__Salesforce_User__c") == "SfdxOrgUser":
                    if self.admin_taken:
                        f.pop("MANAERP__Salesforce_User__c")
                    else:
                        f["MANAERP__Salesforce_User__c"] = self.admin_id; self.admin_taken = True

    def load(self, t, items):
        d, resolved = describe(t), self.resolved
        rts = {}
        if "RecordTypeId" in d:
            rts = {r["DeveloperName"]: r["Id"] for r in query("SELECT Id, DeveloperName FROM RecordType WHERE SObjectType='%s'" % t)}

        ref_fields = {k for k in d if d[k]["type"] == "reference"}
        cols = {k for _, r in items for k in r if k in d and d[k]["type"] not in COMPOUND and not d[k].get("calculated")}
        # RecordTypeId takes part in matching only when every source value is a DeveloperName that
        # build() maps to this org's Id; an Id from another org would never match.
        if "RecordTypeId" in cols and not all(r.get("RecordTypeId") in rts for _, r in items if r.get("RecordTypeId") is not None):
            cols.discard("RecordTypeId")
        pick = ["Id"] + sorted(cols)
        try:
            existing = query("SELECT %s FROM %s" % (",".join(pick), t))
        except Exception:
            pick = ["Id"] + [k for k in sorted(cols) if k in KEY_CANDIDATES or k in ref_fields]
            existing = query("SELECT %s FROM %s" % (",".join(pick), t))
        # Both sides of the signature use the same columns: queried, and kept by build() (createable).
        sig_cols = {k for k in pick if k != "Id" and d[k].get("createable")}
        key_field = next((k for k in KEY_CANDIDATES if all(k in r and r[k] is not None for _, r in items)), None)

        # never duplicate: if the org already holds as many rows as the source and there is no natural key, only map
        skip_create = len(existing) >= len(items) and not key_field
        used = set()  # org rows already mapped to a source record
        pending = list(items)
        matched = created = failed = skipped = 0
        note, planned = "", []
        # Records that point at other records of the same type (Org -> Brand -> Center) resolve level by
        # level: each pass creates what it can, so the next pass can point at it. Stop when a pass makes no progress.
        while pending:
            again, batch = [], []
            for rid, r in pending:
                fields, unresolved = build(r, d, rts, resolved)
                if unresolved:
                    again.append((rid, r))
                    continue
                if t == "Account" and fields.get("MANAERP__Location_Type__c") == "Org":
                    org_rows = query("SELECT Id FROM Account WHERE MANAERP__Location_Type__c='Org' LIMIT 1")
                    if org_rows:
                        used.add(org_rows[0]["Id"]); resolved[rid] = org_rows[0]["Id"]; matched += 1; continue
                hit = find(fields, existing, used, key_field, sig_cols)
                if hit:
                    used.add(hit); resolved[rid] = hit; matched += 1
                else:
                    batch.append((rid, fields))
            if batch and skip_create:
                skipped += len(batch)
            elif batch:
                self.prepare(t, batch)
                if self.apply:
                    for i in range(0, len(batch), 200):
                        chunk = batch[i:i + 200]
                        for (rid, _), (ok, val) in zip(chunk, create_batch(t, [f for _, f in chunk])):
                            if ok:
                                resolved[rid] = val; created += 1
                            else:
                                failed += 1; note = note or val[:140]
                else:
                    for rid, f in batch:
                        resolved[rid] = "DRY:" + rid  # lets dependants be evaluated in a dry run
                        planned.append(f)
                    created += len(batch)
            progress = len(again) < len(pending)
            pending = again
            if not progress:
                break

        notes = []
        if failed:
            notes.append("failed %d: %s" % (failed, note))
        if skipped:
            notes.append("skipped create of %d: org already has %d rows (no natural key)" % (skipped, len(existing)))
        if planned:
            notes.append("dry-run " + ", ".join(str(f.get(key_field or "Name") or sorted(f)[:2]) for f in planned[:4]))
        if pending:
            notes.append("unresolved-refs=%d" % len(pending))
        return Result(t, len(items), matched, created, failed, len(pending), "; ".join(notes))


def exit_status(results):
    return 1 if any(r.failed or r.unresolved for r in results) else 0


# ---- run ----------------------------------------------------------------------------------------
def config_value(name):
    """a config.env setting: mlocal exports them all; read the file only when this step runs on its own"""
    if name in os.environ:
        return os.environ[name]
    cfg = os.path.join(os.environ.get("ML_HOME") or os.path.expanduser("~/.manabie-local"), "config.env")
    return subprocess.run(["bash", "-c", '[ ! -f "$1" ] || . "$1" >/dev/null 2>&1; printf %s "${!2:-}"', "config", cfg, name],
                          capture_output=True, text=True).stdout


def local_org():
    """the org mlocal uses; stops when it is not a local scratch org (both rules live in lib/local-org.bash)"""
    rule = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../lib/local-org.bash")
    org = subprocess.run(["bash", rule, "--mlocal-org"], capture_output=True, text=True).stdout.strip()
    if subprocess.run(["bash", rule, org]).returncode != 0:
        sys.exit("  FAIL %s is not a local scratch org; mlocal only works on those" % org)
    return org


def partner_id_remap(source_files):
    """Partner ids in the repo sample data that staging tenant 100016 (Salesforce Manabie Dev) does not have.
    Product offering sync looks the academic year up by partner id, so an unknown one fails every product push
    ("Academic year id ... not be founded in Manabie master data"). Map them to an existing staging row."""
    year = config_value("ACADEMIC_YEAR_PARTNER_ID")
    in_source = any('"%s"' % SAMPLE_ACADEMIC_YEAR in pathlib.Path(f).read_text() for f in source_files if "Academic_Year" in f)
    if year and not in_source:
        print("  warn ACADEMIC_YEAR_PARTNER_ID=%s is not used: the sample data has no academic year %s, so its years keep their own partner ids, "
              "and other developers' syncs point those staging rows at their orgs too" % (year, SAMPLE_ACADEMIC_YEAR), file=sys.stderr)
    if not year:
        year = SHARED_ACADEMIC_YEAR
        if in_source:
            print("  warn ACADEMIC_YEAR_PARTNER_ID is not set: using '%s', which other developers' syncs also point at their orgs" % year, file=sys.stderr)
    return {("MANAERP__Academic_Year__c", SAMPLE_ACADEMIC_YEAR): year}


def main():
    global ORG
    args = argparse.ArgumentParser(description="Gap-fill the sample data.", allow_abbrev=False)
    mode = args.add_mutually_exclusive_group()
    mode.add_argument("--apply", action="store_true", help="create the missing records")
    mode.add_argument("--dry-run", action="store_true", help="only print the plan (the default)")
    apply = args.parse_args().apply
    ORG = local_org()
    os.chdir(config_value("REPO_ROOT") or subprocess.run(["git", "rev-parse", "--show-toplevel"], capture_output=True, text=True).stdout.strip())
    files = glob.glob("scripts/data/data/*.json")
    source = load_source(files, partner_id_remap(files))
    loader = Loader(apply)
    results = [loader.load(t, items) for t, items in source.items() if t not in SKIP_TYPES]
    print("%-44s %6s %7s %7s  %s" % ("object", "source", "matched", "create", "notes"))
    for r in results:
        print("%-44s %6d %7d %7d  %s" % (r.type, r.source, r.matched, r.created, r.notes))
    return exit_status(results)


if __name__ == "__main__":
    try:
        sys.exit(main())
    except RuntimeError as e:
        sys.exit("  FAIL %s" % e)
