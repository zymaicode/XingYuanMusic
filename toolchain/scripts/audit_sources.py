"""Read xy-logs date partitions, emit aggregate statistics only."""
import collections
import gzip
import hashlib
import json
import math
import pathlib
import re
import sys

ROOT = pathlib.Path(sys.argv[1])
START, END, TARGET = sys.argv[2:5]
counts = collections.Counter()
rows = collections.defaultdict(list)
seen = set()
versions = collections.Counter()
reasons = collections.Counter()
events = collections.Counter()
sources = {'Migu', 'FiveSing', 'Netease', 'Kugou', 'QQ', 'Kuwo', 'Soda'}
platforms = {'kg', 'tx', 'kw', 'wy', 'mg', 'bd'}


def script(value):
    names = {'builtin:' + s for s in 'changqing fish flower helloworld huanyin huibq sixyin xinghai xinghai2 xinglan'.split()}
    return value if value in names else 'other'


def observe(x, version):
    cohorts = ['all', 'target'] if version == TARGET else ['all']
    for cohort in cohorts:
        event = x.get('evt')
        src = x.get('src', '')
        platform = x.get('plat')
        ms = x.get('ms')
        ok = x.get('ok') is True
        if event in ('musicdl.source.search', 'musicdl.source.resolve', 'musicdl.track.resolve'):
            name = str(src).replace('MusicClient', '')
            label = name if name in sources else 'other'
        elif event == 'fetch.attempt':
            label = platform if platform in platforms else 'other'
            if ok:
                tiers = ('128k','320k','flac','flac24bit','hires')
                req, got = (x.get(field) if x.get(field) in tiers else 'other' for field in ('req','got'))
                reasons[cohort, 'quality', req, got] += 1
                reasons[cohort, 'lowerStep' if x.get('degraded') else 'firstStep', 'different' if x.get('downgraded') else 'same'] += 1
            if not ok:
                detail = str(x.get('detail', ''))
                kind = next((k for k in ('关闭','无启用','熔断','超时','timeout','失败') if k in detail), 'other')
                reasons[cohort, label, kind] += 1
        elif event == 'lin.dispatch':
            # Winner-only rows have no per-script attempt denominator.
            ok = bool(x.get('winner'))
            label = script(x.get('winner')) if ok else 'no_winner'
            if not ok:
                raced, failed = x.get('raced', 0), x.get('failLog', 0)
                if (x.get('timeout') and type(raced) is int and type(failed) is int
                        and raced > 0 and failed >= raced):
                    reasons[cohort, 'all_failed_by_deadline'] += 1
                if x.get('exhausted'):
                    reasons[cohort, 'exhausted'] += 1
                if x.get('timeout'):
                    reasons[cohort, 'deadline'] += 1
            elif x.get('l2Fired'):
                reasons[cohort, 'tier', 1 if x.get('tier') == 1 else 2] += 1
        elif event == 'lin.attempt':
            label = script(src)
            if x.get('outcome') == 'superseded':
                reasons[cohort, label, 'superseded'] += 1
                continue
        elif event == 'player':
            name = x.get('event')
            if name in ('firstProgress','request.issued','action.pause','load.deadlineExceeded','load.begin','load.end','play.command.sent','play.command.error'):
                events[cohort, name] += 1
            if name != 'firstProgress':
                continue
            label = 'progress'
            ms = x.get('elapsedMs')
            ok = True
        elif event in ('source.warm.loaded', 'source.warm.fail'):
            label = script(src)
            ok = event.endswith('loaded')
            event = 'warm'
        elif event == 'fetch.abort':
            reasons[cohort, 'abortTimeout' if x.get('reason') == 'timeout' else 'abortOther'] += 1
            continue
        else:
            continue
        rows[cohort, event, label].append((ok, ms))


for day in sorted(ROOT.glob('20??-??-??')):
    if not START <= day.name <= END:
        continue
    for path in day.glob('*/*.gz'):
        counts['files'] += 1
        match = re.search(r'(\d+\.\d+\.\d+)', path.name)
        version = match[1] if match else '?'
        try:
            with gzip.open(path) as stream:
                for line in stream:
                    key = (path.parent.name, hashlib.sha256(line.strip()).digest())
                    if key in seen:
                        counts['duplicate'] += 1
                        continue
                    seen.add(key)
                    try:
                        x = json.loads(line)
                        if not isinstance(x, dict):
                            raise ValueError()
                        observe(x, version)
                        versions[version] += 1
                    except (ValueError, TypeError):
                        counts['invalid'] += 1
        except (OSError, EOFError):
            counts['bad_gzip'] += 1

print(START, END, TARGET, counts, versions)
print('cohort event source positive_or_observed total timed p50 p95 max')
for key, data in sorted(rows.items()):
    times = sorted(t for _, t in data if type(t) is int and t >= 0)
    stats = [times[math.ceil(len(times)*p)-1] for p in (.5, .95, 1)] if times else []
    print(*key, sum(ok for ok, _ in data), len(data), len(times), *stats)
print(reasons, events)
