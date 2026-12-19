"""Inspect release metadata only. Never unpack or execute upstream code."""
import collections
import hashlib
import json
from pathlib import Path
import sys
import tomllib
import zipfile


def inspect(path):
    with zipfile.ZipFile(path) as archive:
        files = archive.infolist()
        names = {entry.filename for entry in files}
        if len(names) != len(files) or len(files) > 100000:
            raise ValueError('duplicate or excessive archive entries')
        info = archive.getinfo('horizon-mod.toml')
        if info.file_size > 262144:
            raise ValueError('oversized manifest')
        manifest = tomllib.loads(archive.read(info).decode())
        assets = collections.Counter('/'.join(name.split('/')[:3]) for name in names if name.startswith('assets/'))
        return dict(id=manifest.get('id'), version=manifest.get('version'),
                    native='native' in manifest, rust='src/lib.rs' in names,
                    settings='assets/ans/entity/_settings.json' in names,
                    folders=assets.most_common(12), entries=len(names),
                    expanded=sum(entry.file_size for entry in files))


if __name__ == '__main__':
    path = Path(sys.argv[1])
    with path.open('rb') as stream:
        if hashlib.file_digest(stream, 'sha256').hexdigest() != '93b67a61f0a717a092fb5d40088387b2a6b7c3276ae57a07c10319e1683ff956':
            raise ValueError('unexpected ActionsAndRust mod2 digest')
    print('::notice::' + json.dumps(inspect(path)).replace('%', '%25'))
