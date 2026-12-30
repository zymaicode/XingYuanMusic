import gzip
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


class AuditTests(unittest.TestCase):
    def test_scope_dedup_redaction_and_race_outcomes(self):
        with tempfile.TemporaryDirectory() as tmp:
            for day in ['2026-12-30', '2026-12-29', 'feedback']:
                folder = Path(tmp) / day / 'private-device'
                folder.mkdir(parents=True)
                sample = dict(evt='lin.attempt', src='private-script',
                              detail='private-detail', ms=30, ok=False)
                with gzip.open(folder / 'sample-0.5.3.jsonl.gz', 'wt') as out:
                    for state in ['failed', 'failed', 'superseded', 'timeout', 'winner']:
                        print(json.dumps({**sample, 'outcome': state,
                                          'ok': state == 'winner'}), file=out)
                    print(json.dumps(dict(evt='lin.dispatch', winner='',
                                          exhausted=True, raced=2, failLog=2)), file=out)
                    print('invalid', file=out)
            result = subprocess.check_output([
                sys.executable, str(Path(__file__).with_name('audit_sources.py')),
                tmp, '2026-12-30', '2026-12-30', '0.5.3',
            ], text=True)
            self.assertNotIn('private-', result)
            self.assertIn("'files': 1", result)
            self.assertIn("'duplicate': 1", result)
            self.assertIn("'invalid': 1", result)
            self.assertIn('target lin.attempt other 1 3 3 30 30 30', result)
            self.assertIn("('target', 'other', 'superseded'): 1", result)
            self.assertIn("('target', 'exhausted'): 1", result)
            self.assertNotIn('all_failed_by_deadline', result)


if __name__ == '__main__':
    unittest.main()
