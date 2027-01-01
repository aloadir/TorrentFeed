"""Validate the bundled interface catalog and Objective-C format arguments."""
import re
from pathlib import Path

root = Path(__file__).resolve().parents[1]
tokens = re.compile(r'%(?:[-+0-9.]*)(?:ll|l)?[@dfiu%g]')
keys = set()
for i, line in enumerate((root / 'Res/Interface.txt').read_text(encoding='utf8').splitlines(), 1):
    cols = line.split('|')
    assert len(cols) == 7 and all(x.strip() for x in cols), (i, cols)
    assert all(x == x.strip() and "\ufffd" not in x and "\x00" not in x for x in cols), i
    key = cols[0]
    assert key not in keys, (i, key)
    keys.add(key)
    for text in cols[1:]:
        assert tokens.sub('', key).count('%') == tokens.sub('', text).count('%'), (i, key, text)
        assert tokens.findall(text) == tokens.findall(key), (i, key, text)
used = set()
for path in (root / 'App').glob('*.m*'):
    used.update(re.findall(r'\bL\(@"([^"]+)"\)', path.read_text(encoding='utf8')))
assert not (used - keys), sorted(used - keys)
print(f'Localization PASS | {len(keys)} entries | 7 languages')
