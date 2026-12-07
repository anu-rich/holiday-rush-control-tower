"""Download the contest dataset named in data/contest/dataset.json and check each file's SHA-256.

The contest asks entries to download the CrunchCo dataset at setup instead of shipping it. The
manifest pins the files to one commit of the contest's setup repository and lists the SHA-256 of
each; fetch() makes sure every file is in the target folder with exactly that content:

  1. a file already in the target folder with the right SHA-256 is kept;
  2. a file in one of the local folders with the right SHA-256 is copied (for example the 17 files
     copied into data/contest/ on a machine without access to GitHub);
  3. any other file is downloaded from the manifest's download URL (three tries) and checked.

A file that cannot be downloaded or has another SHA-256 stops everything with DatasetError, whose
message says which file, from where, and what to do.

Used by the install step (HRCT.Data.Loader, through Embedded Python) and by
tools/generate_capacity.py. Standard library only.
"""
import hashlib
import json
import os
import shutil
import time
import urllib.parse
import urllib.request

USER_AGENT = 'holiday-rush-control-tower/0.2 (+https://github.com/anu-rich/holiday-rush-control-tower)'


class DatasetError(Exception):
    """The contest dataset is not complete and cannot be completed."""


def sha256_of(path):
    digest = hashlib.sha256()
    with open(path, 'rb') as f:
        for block in iter(lambda: f.read(1 << 20), b''):
            digest.update(block)
    return digest.hexdigest()


def _write(path, data):
    with open(path + '.part', 'wb') as f:
        f.write(data)
    os.replace(path + '.part', path)


def fetch(manifest_path, target_dir, local_dirs=(), tries=3, timeout=60):
    """Make target_dir hold every file of the manifest. Returns {commit, kept, copied, downloaded}."""
    with open(manifest_path, encoding='utf-8') as f:
        manifest = json.load(f)
    os.makedirs(target_dir, exist_ok=True)
    report = {'commit': manifest['commit'], 'kept': [], 'copied': [], 'downloaded': []}
    for item in manifest['files']:
        name, wanted = item['name'], item['sha256'].lower()
        target = os.path.join(target_dir, name)
        if os.path.isfile(target) and sha256_of(target) == wanted:
            report['kept'].append(name)
            continue
        local = [os.path.join(d, name) for d in local_dirs if d]
        local = next((p for p in local if os.path.isfile(p) and sha256_of(p) == wanted), None)
        if local:
            shutil.copyfile(local, target + '.part')
            os.replace(target + '.part', target)
            report['copied'].append(name)
            continue
        url = manifest['download'] + urllib.parse.quote(name)
        failure = None
        for attempt in range(1, tries + 1):
            try:
                request = urllib.request.Request(url, headers={'User-Agent': USER_AGENT})
                with urllib.request.urlopen(request, timeout=timeout) as response:
                    data = response.read()
                failure = None
                break
            except Exception as error:  # network errors, HTTP errors, timeouts
                failure = error
                if attempt < tries:
                    time.sleep(3 * attempt)
        if failure is not None:
            raise DatasetError(
                f'Cannot download the contest dataset file {name} from {url} '
                f'({type(failure).__name__}: {failure}). The install needs internet access to '
                f'raw.githubusercontent.com. Without it, download the {len(manifest["files"])} files of '
                f'folder "{manifest["folder"]}" at commit {manifest["commit"]} of {manifest["repository"]}, '
                f'put them into data/contest/ and build again.')
        got = hashlib.sha256(data).hexdigest()
        if got != wanted:
            raise DatasetError(
                f'The contest dataset file {name} downloaded from {url} has SHA-256 {got}, '
                f'not {wanted} as data/contest/dataset.json expects. The install stops rather than '
                f'load different data.')
        _write(target, data)
        report['downloaded'].append(name)
    return report
