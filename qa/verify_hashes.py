from __future__ import annotations
import hashlib,json
from pathlib import Path
root=Path(__file__).resolve().parents[1];task=root/'task';expected=json.loads((root/'qa/expected_hashes.json').read_text(encoding='utf-8'))
actual={n:hashlib.sha256((task/n).read_bytes()).hexdigest() for n in expected}
if actual!=expected:raise SystemExit(f'attachment hash mismatch: {actual}')
print(json.dumps(actual,sort_keys=True))
