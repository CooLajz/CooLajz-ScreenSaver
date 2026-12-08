#!/usr/bin/env python3
"""Build a Developer ID DMG; optionally notarize and staple. Never publishes."""
import argparse
import hashlib
import json
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parent.parent
APP_NAME = 'CooLajz ScreenSaver.app'


def run(*args, capture=False):
    result = subprocess.run([str(x) for x in args], cwd=ROOT, check=True,
                            stdout=subprocess.PIPE if capture else None, text=True)
    return result.stdout if capture else None


def version():
    versions = []
    for name in ['App', 'Extension', 'Saver']:
        info = plistlib.loads((ROOT / f'Resources/{name}-Info.plist').read_bytes())
        versions.append((info['CFBundleShortVersionString'], info['CFBundleVersion']))
    if len(set(versions)) != 1 or not re.fullmatch(r'\d+\.\d+\.\d+', versions[0][0]):
        raise SystemExit('Verze aplikace, rozšíření a spořiče se musí shodovat.')
    return versions[0][0]


def verify(app, identity):
    run('codesign', '--verify', '--deep', '--strict', app)
    for bundle in [app, app/'Contents/PlugIns/AtlasExtension.appex',
                   app/'Contents/Resources/Atlas.saver']:
        info = plistlib.loads((bundle/'Contents/Info.plist').read_bytes())
        if info['CFBundleShortVersionString'] != version():
            raise SystemExit('Nesouhlasí verze sestaveného balíčku.')
        executable = bundle/'Contents/MacOS'/info['CFBundleExecutable']
        archs = run('lipo', '-archs', executable, capture=True).split()
        if set(archs) != {'arm64', 'x86_64'}:
            raise SystemExit('Balíček není univerzální arm64/x86_64.')
        if identity:
            details = subprocess.run(['codesign', '-dvvv', str(bundle)],
                                     capture_output=True, text=True, check=True).stderr
            if 'Authority=Developer ID Application:' not in details or 'runtime' not in details or 'Timestamp=' not in details:
                raise SystemExit('Chybí distribuční podpis, hardened runtime nebo časové razítko.')
    if (app/'Contents/Frameworks').exists():
        raise SystemExit('Neočekávané frameworky; vydání Atlasu neobsahuje updater.')
    extension = app/'Contents/PlugIns/AtlasExtension.appex'
    entitlements = run('codesign', '-d', '--entitlements', ':-', extension, capture=True)
    if not plistlib.loads(entitlements.encode()).get('com.apple.security.app-sandbox'):
        raise SystemExit('Rozšíření nemá sandbox.')


def notarize(path, profile, label, work):
    response = json.loads(run('xcrun', 'notarytool', 'submit', path,
                              '--keychain-profile', profile, '--output-format', 'json', capture=True))
    (work/f'notary-{label}-submit.json').write_text(json.dumps(response, indent=2)+'\n')
    submission = response['id']
    print(f'Čekám na notarizaci {label}: {submission}', flush=True)
    response = json.loads(run('xcrun', 'notarytool', 'wait', submission,
                              '--keychain-profile', profile, '--timeout', '20m',
                              '--output-format', 'json', capture=True))
    (work/f'notary-{label}.json').write_text(json.dumps(response, indent=2)+'\n')
    if response.get('status') != 'Accepted':
        run('xcrun', 'notarytool', 'log', submission, '--keychain-profile', profile)
        raise SystemExit(f'Apple nepřijal {label}.')
    if path.suffix != '.zip':
        run('xcrun', 'stapler', 'staple', path)
        run('xcrun', 'stapler', 'validate', path)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--identity', required=True)
    parser.add_argument('--notary-profile')
    parser.add_argument('--skip-build', action='store_true')
    parser.add_argument('--resume', action='store_true',
                        help='Použije již podepsanou aplikaci ve stagingu; nesestavuje ani nepřepisuje ji.')
    args = parser.parse_args()
    v = version()
    identities = run('security', 'find-identity', '-v', '-p', 'codesigning', capture=True)
    if not any(args.identity in line and 'Developer ID Application:' in line for line in identities.splitlines()):
        raise SystemExit('Platný certifikát Developer ID Application nebyl nalezen.')
    # Sign outside File Provider storage, which may reintroduce FinderInfo.
    work = Path('/private/tmp')/('atlas-release-'+hashlib.sha256(str(ROOT).encode()).hexdigest()[:12])
    work.mkdir(parents=True, exist_ok=True)
    app = work/APP_NAME
    if not args.resume:
        if not args.skip_build:
            run(ROOT/'script/build_and_run.sh', '--build')
        if app.exists():
            shutil.rmtree(app)
        run('ditto', '--norsrc', '--noextattr', ROOT/'dist'/APP_NAME, app)
        run('xattr', '-cr', app)
        for bundle in [app/'Contents/Resources/Atlas.saver',
                       app/'Contents/PlugIns/AtlasExtension.appex', app]:
            command = ['codesign', '--force', '--sign', args.identity, '--options', 'runtime', '--timestamp']
            if bundle.suffix == '.appex':
                command += ['--entitlements', ROOT/'Resources/Extension.entitlements']
            run(*command, bundle)
    verify(app, args.identity)
    archive = work/'Atlas-notarization.zip'
    if args.notary_profile:
        run('ditto', '-c', '-k', '--norsrc', '--noextattr', '--keepParent', app, archive)
        notarize(archive, args.notary_profile, 'app', work)
        # Tickets belong to the extracted app, not the submitted ZIP.
        run('xcrun', 'stapler', 'staple', app)
        run('xcrun', 'stapler', 'validate', app)
        run('spctl', '--assess', '--type', 'execute', '--verbose=4', app)
        archive.unlink()
    tools = ROOT/'.build/dmg-tools'
    python = tools/'bin/python3'
    if not python.exists():
        run('python3', '-m', 'venv', tools)
    run(python, '-m', 'pip', '--disable-pip-version-check', '-q', 'install',
        'ds-store==1.3.1', 'mac-alias==2.2.2')
    release = ROOT/'dist/releases'
    release.mkdir(parents=True, exist_ok=True)
    suffix = '' if args.notary_profile else '-candidate'
    dmg = release/f'Atlas-ScreenSaver-v{v}-macOS-universal{suffix}.dmg'
    with tempfile.TemporaryDirectory(prefix='atlas-dmg-', dir='/private/tmp') as temporary:
        temporary = Path(temporary)
        content = temporary/'content'
        (content/'.background').mkdir(parents=True)
        (content/'.documentation').mkdir()
        run('ditto', '--norsrc', '--noextattr', app, content/APP_NAME)
        (content/'Applications').symlink_to('/Applications')
        for source in [ROOT/'LICENSE', ROOT/'docs/INSTALL-macOS.txt']:
            shutil.copy2(source, content/'.documentation'/source.name)
        run('swift', '-module-cache-path', ROOT/'.build/ReleaseModuleCache',
            ROOT/'script/dmg/background.swift', content/'.background/background.png')
        writable = temporary/'layout.dmg'
        run('hdiutil', 'create', '-ov', '-fs', 'HFS+', '-format', 'UDRW',
            '-volname', 'Atlas', '-srcfolder', content, writable)
        mount = temporary/'mount'
        run('hdiutil', 'attach', '-nobrowse', '-mountpoint', mount, writable)
        try:
            run(python, ROOT/'script/dmg/layout.py', mount)
        finally:
            run('hdiutil', 'detach', mount)
        run('hdiutil', 'convert', writable, '-format', 'UDZO', '-ov', '-o', dmg)
    run('codesign', '--force', '--sign', args.identity, '--timestamp', dmg)
    run('hdiutil', 'verify', dmg)
    run('codesign', '--verify', '--strict', dmg)
    if args.notary_profile:
        notarize(dmg, args.notary_profile, 'dmg', work)
        run('spctl', '--assess', '--type', 'open', '--context', 'context:primary-signature',
            '--verbose=4', dmg)
        for stale in release.glob(f'Atlas-ScreenSaver-v{v}-macOS-universal-candidate.dmg*'):
            stale.unlink()
    digest = hashlib.sha256(dmg.read_bytes()).hexdigest()
    Path(str(dmg)+'.sha256').write_text(f'{digest}  {dmg.name}\n')
    reports = ROOT/'.build/release'
    reports.mkdir(parents=True, exist_ok=True)
    for report in work.glob('notary-*.json'):
        shutil.copy2(report, reports/report.name)
    print(f'Balíček: {dmg}', flush=True)
    print('Notarizovaný release.' if args.notary_profile else 'Podepsaný kandidát bez notarizace; zatím není určen ke zveřejnění.')


if __name__ == '__main__':
    main()
