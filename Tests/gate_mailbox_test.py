import sys
import tempfile
import uuid
import subprocess
import time
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from Scripts.garden_run import Ticket

with tempfile.TemporaryDirectory(prefix="test-gate-") as name:
    root = Path(name)
    first = Ticket(root, "Codex", "build", Path("/example/星河-3.2.5/源码"),
                   ["xcodebuild", "-configuration", "Release", "-destination", "generic/platform=macOS", "build"])
    time.sleep(.02)
    second = Ticket(root, "Devin", "simulator", Path("/example/Other"))
    time.sleep(.02)
    third = Ticket(root, "Antigravity", "build", Path("/example/时景"))
    for t in [first, second, third]:
        t.report("waiting", "ready")
    # A corrupt receipt, a symlink and a duplicate under the wrong name cannot become jobs.
    (root / (str(uuid.uuid4()) + ".job")).write_text("{")
    (root / (str(uuid.uuid4()) + ".job")).symlink_to(first.file)
    (root / (str(uuid.uuid4()) + ".job")).write_bytes(first.file.read_bytes())
    for malformed in [first.file.read_text().replace('"compile"', '"spoof"'),
                      second.file.read_text().replace('"simulator"', '"simulator", "detail": {"work":"test"}')]:
        source = first if "spoof" in malformed else second
        fake = str(uuid.uuid4())
        (root / (fake + ".job")).write_text(malformed.replace(source.id, fake))
    subprocess.run([sys.argv[1], name], check=True)
    assert (first.decision(), second.decision()) == ("go", "cancel")
    assert third.decision() == "hold"
    print("PASS real Python receipts, typed Swift grants and cancellation, invalid files ignored")
