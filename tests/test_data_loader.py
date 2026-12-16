#!/usr/bin/env python3
"""mlocal/steps/40-data.py without an org: matching, references, collisions, exit status.   tests/test_data_loader.py"""
import contextlib, importlib.util, io, json, os, subprocess, tempfile, unittest
from unittest import mock

# never read this machine's config.env or sf files
_home = tempfile.TemporaryDirectory()
os.environ.update(HOME=_home.name, ML_HOME=_home.name)
for _k in ("ORG_ALIAS", "REPO_ROOT", "ACADEMIC_YEAR_PARTNER_ID", "ERP_SF_LOCAL_ORG", "CLAUDE_PLUGIN_OPTION_LOCAL_ORG"):
    os.environ.pop(_k, None)

PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../erp-sf/mlocal/steps/40-data.py")
spec = importlib.util.spec_from_file_location("data_loader", PATH)
dl = importlib.util.module_from_spec(spec)
spec.loader.exec_module(dl)

AY = "MANAERP__Academic_Year__c"
PID = "MANAERP__Partner_Internal_Id__c"


def field(name, type="string", createable=True, calculated=False):
    return {"name": name, "type": type, "createable": createable, "calculated": calculated}


class Pure(unittest.TestCase):
    def test_norm(self):
        self.assertEqual(dl.norm(1), dl.norm("1.0"))
        self.assertEqual(dl.norm("2026-04-01T00:00:00.000+0000"), dl.norm("2026-04-01T00:00:00.000Z"))
        self.assertEqual(dl.norm(" A "), "A")
        self.assertIs(dl.norm(False), False)
        self.assertNotEqual(dl.norm(True), dl.norm(1.5))

    def test_build(self):
        d = {f["name"]: f for f in [field("Name"), field("Auto", createable=False), field("RecordTypeId", "reference"), field("Up", "reference"), field("Where", "location")]}
        got, missing = dl.build({"Name": "n", "Auto": 1, "Gone": 2, "Empty": None, "Where": 3, "RecordTypeId": "Student", "Up": "AccountRef1"}, d, {"Student": "012"}, {"AccountRef1": "001"})
        self.assertEqual((got, missing), ({"Name": "n", "RecordTypeId": "012", "Up": "001"}, None))
        self.assertEqual(dl.build({"Up": "AccountRef9"}, d, {}, {})[1], "AccountRef9")

    def test_find(self):
        rows = [{"Id": "1", "Name": "a", "Flag": False}, {"Id": "2", "Name": "a", "Flag": True}]
        self.assertEqual(dl.find({"Name": "a"}, rows, set(), "Name", set()), "1")
        self.assertEqual(dl.find({"Name": "a"}, rows, {"1"}, "Name", set()), "2")
        self.assertIsNone(dl.find({"Name": "b"}, rows, set(), "Name", set()))
        self.assertEqual(dl.find({"Name": "a", "Flag": True}, rows, set(), None, {"Name", "Flag"}), "2")
        self.assertEqual(dl.find({"Name": "a"}, rows, set(), None, {"Name", "Flag"}), "1")  # org defaults ignored

    def test_exit_status(self):
        ok = dl.Result("T", 1, 1, 0, 0, 0, "a note that says failed")
        self.assertEqual(dl.exit_status([ok]), 0)
        self.assertEqual(dl.exit_status([ok, ok._replace(failed=1)]), 1)
        self.assertEqual(dl.exit_status([ok, ok._replace(unresolved=1)]), 1)


class Source(unittest.TestCase):
    def test_order_and_remap(self):
        with tempfile.TemporaryDirectory() as t:
            for n, typ, pid in [(10, "Z__c", "dev_2026"), (2, AY, "dev_2026")]:
                with open("%s/%d-%s.json" % (t, n, typ), "w") as f:
                    json.dump({"records": [{"attributes": {"type": typ, "referenceId": "%sRef1" % typ[0]}, PID: pid}]}, f)
            files = [os.path.join(t, f) for f in os.listdir(t)]
            got = dl.load_source(files, {(AY, "dev_2026"): "mine"})
            self.assertEqual(list(got), [AY, "Z__c"])
            self.assertEqual(got[AY][0][1][PID], "mine")
            self.assertEqual(got["Z__c"][0][1][PID], "dev_2026")

    def remap(self, env, content):
        with tempfile.TemporaryDirectory() as t:
            f = t + "/4-MANAERP__Academic_Year__c.json"
            with open(f, "w") as fh:
                fh.write(content)
            err = io.StringIO()
            with mock.patch.dict(os.environ, env), contextlib.redirect_stderr(err):
                return dl.partner_id_remap([f])[(AY, "dev_2026")], err.getvalue()

    def test_academic_year(self):
        self.assertEqual(self.remap({"ACADEMIC_YEAR_PARTNER_ID": "mine"}, '"dev_2026"'), ("mine", ""))
        year, err = self.remap({"ACADEMIC_YEAR_PARTNER_ID": ""}, '"dev_2026"')
        self.assertEqual(year, "2026 Local Only")
        self.assertIn("ACADEMIC_YEAR_PARTNER_ID", err)
        self.assertEqual(self.remap({"ACADEMIC_YEAR_PARTNER_ID": ""}, '"dev_2025"')[1], "")  # not used, no warning
        self.assertIn("mine is not used", self.remap({"ACADEMIC_YEAR_PARTNER_ID": "mine"}, '"dev_2025"')[1])

    def test_academic_year_from_config_env(self):
        """run without mlocal, the step reads config.env itself; mlocal's environment wins, blank included"""
        with tempfile.TemporaryDirectory() as t:
            with open(t + "/config.env", "w") as f:
                f.write("ACADEMIC_YEAR_PARTNER_ID='my year'  # mine\n")
            self.assertEqual(self.remap({"ML_HOME": t}, '"dev_2026"'), ("my year", ""))
            self.assertEqual(self.remap({"ML_HOME": t, "ACADEMIC_YEAR_PARTNER_ID": ""}, '"dev_2026"')[0], "2026 Local Only")
        self.assertEqual(self.remap({"ML_HOME": t}, '"dev_2026"')[0], "2026 Local Only")  # no config.env


class Org:
    """a fake org: {type: [rows]}"""
    def __init__(self, rows, reject=()):
        self.rows, self.reject, self.n, self.asked = rows, reject, 0, []

    def query(self, q):
        self.asked.append(q)
        t = q.split(" FROM ")[1].split(" ")[0]
        if t == "User":
            return [{"Id": "005"}]
        if t == "RecordType":
            return [{"Id": "012", "DeveloperName": "Student"}]
        if "Current_Academic_Year__c = true" in q:
            return [r for r in self.rows.get(t, []) if r.get("MANAERP__Current_Academic_Year__c")]
        if "Location_Type__c='Org'" in q:
            return [r for r in self.rows.get(t, []) if r.get("MANAERP__Location_Type__c") == "Org"]
        if "Salesforce_User__c" in q and "WHERE" in q:
            return [r for r in self.rows.get(t, []) if r.get("MANAERP__Salesforce_User__c") == "005"]
        return list(self.rows.get(t, []))

    def describe(self, t):
        fs = [field(PID), field("Name"), field("ParentId", "reference"), field("MANAERP__Location_Type__c"), field("MANAERP__Current_Academic_Year__c", "boolean"), field("MANAERP__Sequence__c", "double"),
              field("MANAERP__Salesforce_User__c", "reference"), field("RecordTypeId", "reference"), field("Total__c", "double", createable=False, calculated=True)]
        return {f["name"]: f for f in fs}

    def create(self, t, records):
        out = []
        for r in records:
            if r.get("Name") in self.reject:
                out.append((False, "rejected " + r["Name"])); continue
            self.n += 1
            self.rows.setdefault(t, []).append(dict(r, Id="new%d" % self.n))
            out.append((True, "new%d" % self.n))
        return out


class Load(unittest.TestCase):
    def load(self, org, t, items, apply=True):
        with mock.patch.multiple(dl, query=org.query, describe=org.describe, create_batch=org.create):
            return dl.Loader(apply).load(t, items)

    def accounts(self):
        return [("AccountRef1", {PID: "org", "Name": "Org", "MANAERP__Location_Type__c": "Org"}),
                ("AccountRef3", {PID: "c", "Name": "Center", "ParentId": "AccountRef2"}),
                ("AccountRef2", {PID: "b", "Name": "Brand", "ParentId": "AccountRef1"})]

    def test_hierarchy_then_rerun_creates_nothing(self):
        org = Org({})
        r = self.load(org, "Account", self.accounts())
        self.assertEqual((r.created, r.failed, r.unresolved), (3, 0, 0))
        r = self.load(org, "Account", self.accounts())
        self.assertEqual((r.matched, r.created), (3, 0))

    def test_failure_is_counted_and_leaves_children_unresolved(self):
        r = self.load(Org({}, reject={"Brand"}), "Account", self.accounts())
        self.assertEqual((r.created, r.failed, r.unresolved), (1, 1, 1))
        self.assertIn("rejected Brand", r.notes)

    def test_dry_run_writes_nothing(self):
        org = Org({})
        r = self.load(org, "Account", self.accounts(), apply=False)
        self.assertEqual((r.created, org.rows), (3, {}))

    def test_one_current_academic_year(self):
        org = Org({})
        self.load(org, AY, [("YRef%d" % i, {PID: str(i), "Name": str(i), "MANAERP__Current_Academic_Year__c": True}) for i in (1, 2)])
        self.assertEqual([r["MANAERP__Current_Academic_Year__c"] for r in org.rows[AY]], [True, False])

    def test_grade_sequences_stay_unique(self):
        org = Org({"MANAERP__Grade__c": [{"Id": "g", PID: "x", "MANAERP__Sequence__c": 1.0}]})
        self.load(org, "MANAERP__Grade__c", [("GRef%d" % i, {PID: str(i), "MANAERP__Sequence__c": s}) for i, s in ((1, 1), (2, None), (3, 5000))])
        seqs = [int(r["MANAERP__Sequence__c"]) for r in org.rows["MANAERP__Grade__c"]]
        self.assertEqual(len(set(seqs)), 4)
        self.assertLessEqual(max(seqs), 999)

    def test_no_natural_key_creates_nothing_when_the_org_has_as_many_rows(self):
        org = Org({"Link__c": [{"Id": "a", "ParentId": "x"}, {"Id": "b", "ParentId": "y"}]})
        r = self.load(org, "Link__c", [("LRef1", {"ParentId": "x"}), ("LRef2", {"ParentId": "z"})])
        self.assertEqual((r.matched, r.created, len(org.rows["Link__c"])), (1, 0, 2))
        self.assertIn("skipped create of 1", r.notes)

    def test_reuses_the_one_org_account(self):
        org = Org({"Account": [{"Id": "o", PID: "other", "Name": "Other", "MANAERP__Location_Type__c": "Org"}]})
        r = self.load(org, "Account", self.accounts())
        self.assertEqual((r.matched, r.created), (1, 2))
        self.assertEqual([a["ParentId"] for a in org.rows["Account"] if a.get("Name") == "Brand"], ["o"])

    def test_only_one_contact_gets_the_admin_user(self):
        people = [("ContactRef%d" % i, {"Name": str(i), "MANAERP__Salesforce_User__c": "SfdxOrgUser"}) for i in (1, 2)]
        org = Org({})
        self.load(org, "Contact", people)
        self.assertEqual([c.get("MANAERP__Salesforce_User__c") for c in org.rows["Contact"]], ["005", None])
        org = Org({"Contact": [{"Id": "c", "Name": "admin", "MANAERP__Salesforce_User__c": "005"}]})
        self.load(org, "Contact", people)
        self.assertEqual([c.get("MANAERP__Salesforce_User__c") for c in org.rows["Contact"][1:]], [None, None])

    def test_record_type_matches_only_by_name(self):
        for source, matched in (("Student", 0), ("012FROMOTHERORG", 1)):
            # no natural key: ParentId and, when it is a name, the record type have to match
            org = Org({"Link__c": [{"Id": "a", "ParentId": "x", "RecordTypeId": "012OTHER"}]})
            self.assertEqual(self.load(org, "Link__c", [("LRef1", {"ParentId": "x", "RecordTypeId": source})]).matched, matched, source)

    def test_calculated_fields_are_not_queried(self):
        org = Org({})
        self.load(org, "Link__c", [("LRef1", {"Name": "n", "Total__c": 3})])
        self.assertFalse([q for q in org.asked if "Total__c" in q])


class Cli(unittest.TestCase):
    """the sf calls themselves, with subprocess.run replaced"""
    def setUp(self):
        self.calls, self.bodies, self.answer = [], [], None
        for p in (mock.patch.object(dl, "ORG", "local_x"), mock.patch.object(dl.subprocess, "run", self.run_sf)):
            p.start(); self.addCleanup(p.stop)

    def run_sf(self, cmd, **kw):
        self.calls.append(cmd)
        out = self.answer
        if "--body" in cmd:
            with open(cmd[cmd.index("--body") + 1][1:]) as f:
                self.bodies.append(json.load(f))
            out = out or [{"success": True, "id": r["Name"]} for r in self.bodies[-1]["records"]]
        return subprocess.CompletedProcess(cmd, 0, json.dumps(out), "")

    def org_of(self, cmd):
        return cmd[cmd.index("--target-org") + 1]

    def test_every_call_names_the_org(self):
        self.answer = {"status": 0, "result": {"records": [], "fields": []}}
        dl.query("SELECT Id FROM X"); dl.describe("X")
        self.answer = None
        self.assertEqual(dl.create_batch("X", [{"Name": "a"}]), [(True, "a")])
        self.assertEqual([self.org_of(c) for c in self.calls], ["local_x"] * 3)

    def test_one_bad_record_does_not_undo_the_others(self):
        dl.create_batch("X", [{"Name": "a"}])
        self.assertIs(self.bodies[0]["allOrNone"], False)

    def test_batches_of_200(self):
        org = Org({})
        with mock.patch.multiple(dl, query=org.query, describe=org.describe):
            r = dl.Loader(True).load("X", [("XRef%d" % i, {"Name": str(i)}) for i in range(250)])
        self.assertEqual(([len(b["records"]) for b in self.bodies], r.created), ([200, 50], 250))

    def test_expired_session_is_an_error_with_its_message(self):
        self.answer = {"status": 1, "message": "Session expired"}
        for f in (lambda: dl.query("SELECT Id FROM X"), lambda: dl.describe("X")):
            self.assertRaisesRegex(RuntimeError, "Session expired", f)
        self.answer = [{"message": "Session expired", "errorCode": "INVALID_SESSION_ID"}]
        for n in (1, 3):
            self.assertRaisesRegex(RuntimeError, "Session expired", dl.create_batch, "X", [{"Name": "a"}] * n)


if __name__ == "__main__":
    unittest.main()
