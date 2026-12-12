import copy
import sqlite3
import tempfile
import unittest
import uuid
from concurrent.futures import ThreadPoolExecutor
from contextlib import closing
from pathlib import Path

from Server.server import SCHEMA, apply, snapshot


def op(**entity):
    return {"id": str(uuid.uuid4()), **entity}


class SyncTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.path = Path(self.tmp.name) / "db"
        with closing(sqlite3.connect(self.path)) as db:
            db.executescript(SCHEMA)
        self.put(op(project=dict(id="p", version=1, name="开发见想", cat="栗子", coat="honey")))
        self.start = dict(id="s", version=1, projectID="p", started=100, duration=10,
                          pauses=[], phase="running", task="", tags=[], note="")
        self.put(op(session=self.start))

    def put(self, change):
        with closing(sqlite3.connect(self.path)) as db, db:
            db.execute("BEGIN IMMEDIATE")
            return apply(db, change)

    def read(self):
        with closing(sqlite3.connect(self.path)) as db:
            return snapshot(db)

    def test_two_concurrent_finishes(self):
        done = dict(self.start, version=2, ended=110, phase="completed")
        changes = [op(session=dict(done, note=note)) for note in ("甲", "乙")]
        with ThreadPoolExecutor(max_workers=2) as pool:
            result = list(pool.map(self.put, changes))
        self.assertEqual(sorted(result), [200, 409])
        winner = changes[result.index(200)]
        self.assertEqual(self.put(winner), 200)
        snap = self.read()
        self.assertEqual(snap["sessions"], [winner["session"]])
        self.assertEqual(snap["rewards"], [dict(sessionID="s", projectID="p")])

    def test_late_start_and_partial_write(self):
        self.assertEqual(self.put(op(session=dict(self.start, id="other"))), 409)
        invalid = dict(self.start, version=2, ended=102, phase="completed")
        with self.assertRaises(ValueError):
            self.put(op(session=invalid))
        self.assertEqual(self.read()["sessions"], [self.start])
        self.assertEqual(self.read()["rewards"], [])

    def test_reusing_an_operation_id_with_different_body(self):
        paused = op(session=dict(self.start, version=2, pauses=[dict(start=103)], phase="paused"))
        self.assertEqual(self.put(paused), 200)
        changed = copy.deepcopy(paused)
        changed["session"]["task"] = "另一个任务"
        self.assertEqual(self.put(changed), 409)
        self.assertEqual(self.read()["sessions"], [paused["session"]])
