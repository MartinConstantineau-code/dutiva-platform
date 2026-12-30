#!/usr/bin/env python3
"""Executable static boundaries for ADR-0002 product isolation.

This guard verifies source-controlled isolation boundaries that can be checked
without a physical device: unique Android application ids with no shared user
id, no iOS keychain/app-group entitlements, product-scoped browser vault names,
and product-scoped service-worker cache names. It is not runtime proof that a
built artifact or deployment preserves those boundaries.
"""
from pathlib import Path
import argparse
import plistlib
import re
import xml.etree.ElementTree as ET

PRODUCTS = ('invest', 'wellness', 'hr', 'careers', 'press', 'ops', 'sentinel', 'library', 'economie')
IOS_BUNDLE_IDS = {
    'invest': 'ca.dutiva.dutivaInvest',
    'wellness': 'ca.dutiva.dutivaWellness',
    'hr': 'ca.dutiva.dutivaHr',
    'careers': 'ca.dutiva.dutivaCareers',
    'press': 'ca.dutiva.dutivaPress',
    'ops': 'ca.dutiva.dutivaOps',
    'sentinel': 'ca.dutiva.dutivaSentinel',
    'library': 'ca.dutiva.dutivaLibrary',
    'economie': 'ca.dutiva.dutivaEconomie',
}
ANDROID_NS = '{http://schemas.android.com/apk/res/android}'
FORBIDDEN_IOS_KEYS = {
    'keychain-access-groups',
    'com.apple.security.application-groups',
    'com.apple.developer.ubiquity-kvstore-identifier',
    'com.apple.developer.icloud-container-identifiers',
}
FORBIDDEN_IOS_PROJECT_MARKERS = FORBIDDEN_IOS_KEYS | {
    'com.apple.KeychainSharing',
    'com.apple.ApplicationGroups',
}


def android_product_errors(product: str, gradle: str, manifests: dict[str, str]) -> list[str]:
    errors = []
    expected = f'ca.dutiva.{product}'
    matches = re.findall(r'applicationId\s*=\s*"([^"]+)"', gradle)
    if matches != [expected]:
        errors.append(f'{product}: expected exactly applicationId {expected}, got {matches}')
    for name, text in sorted(manifests.items()):
        try:
            root = ET.fromstring(text)
        except ET.ParseError as exc:
            errors.append(f'{product}/{name}: malformed Android manifest: {exc}')
            continue
        for key in root.attrib:
            local = key.removeprefix(ANDROID_NS).lower()
            if 'shareduserid' in local:
                errors.append(f'{product}/{name}: forbidden Android sharedUserId')
    return errors


def _walk_plist(value):
    if isinstance(value, dict):
        for key, child in value.items():
            yield key
            yield from _walk_plist(child)
    elif isinstance(value, list):
        for child in value:
            yield from _walk_plist(child)


def ios_entitlement_errors(product: str, name: str, data: bytes) -> list[str]:
    try:
        document = plistlib.loads(data)
    except (plistlib.InvalidFileException, ValueError) as exc:
        return [f'{product}/{name}: malformed entitlement plist: {exc}']
    return [
        f'{product}/{name}: forbidden shared iOS container/keychain entitlement {key}'
        for key in sorted(set(_walk_plist(document)) & FORBIDDEN_IOS_KEYS)
    ]


def ios_bundle_errors(product: str, text: str) -> list[str]:
    expected = IOS_BUNDLE_IDS[product]
    identifiers = re.findall(r'PRODUCT_BUNDLE_IDENTIFIER\s*=\s*([^;]+);', text)
    application_ids = {
        value.strip() for value in identifiers if not value.strip().endswith('.RunnerTests')
    }
    if application_ids != {expected}:
        return [
            f'{product}: expected exactly iOS application bundle id {expected}, '
            f'got {sorted(application_ids)}'
        ]
    return []


def ios_project_errors(product: str, text: str) -> list[str]:
    return [
        f'{product}: forbidden shared iOS capability marker {marker}'
        for marker in sorted(FORBIDDEN_IOS_PROJECT_MARKERS)
        if marker in text
    ]


def web_core_errors(product: str, text: str) -> list[str]:
    errors = []
    if product == 'invest':
        if "const webVaultName = 'invest';" not in text or 'name: webVaultName,' not in text:
            errors.append('invest: browser vault must use the invest-scoped webVaultName constant')
    elif product == 'wellness':
        if "String vaultName = 'wellness'," not in text or 'name: vaultName,' not in text:
            errors.append('wellness: browser vault must default to the wellness-scoped vaultName')
    elif f"name: '{product}'," not in text:
        errors.append(f'{product}: browser vault does not use the exact product-scoped name')

    for match in re.finditer(r"(?:dutivaVault|webVaultKey|replaceWebVaultKey)\('([^']+)'", text):
        name = match.group(1)
        if name != product and not name.startswith(product + '-'):
            errors.append(f'{product}: browser vault helper uses foreign vault name {name}')
    return errors


def web_service_worker_errors(product: str, text: str) -> list[str]:
    errors = []
    required = (
        f"'dutiva-{product}-' + VERSION",
        f"'dutiva-{product}-renderer-' + RENDERER_VERSION",
        f"'dutiva-{product}-page-builds'",
    )
    for needle in required:
        if needle not in text:
            errors.append(f'{product}: missing product-scoped service-worker cache {needle}')
    foreign = sorted(set(re.findall(r"dutiva-([a-z]+)-", text)) - {product})
    if foreign:
        errors.append(f'{product}: service worker references foreign product cache prefixes {foreign}')
    return errors


def wellness_own_server_errors(text: str) -> list[str]:
    if "return 'wellness.db';" not in text:
        return ['wellness: hosted device vault file is not wellness-scoped']
    if "own == null ? 'wellness' : 'wellness-${serverTag(own.url)}';" not in text:
        return ['wellness: own-server browser vault name is not wellness-prefixed']
    return []


def check_tree(root: Path) -> list[str]:
    errors = []
    application_ids = {}
    for product in PRODUCTS:
        app = root / 'apps' / product
        gradle_path = app / 'android' / 'app' / 'build.gradle.kts'
        manifests = {}
        manifest_root = app / 'android' / 'app' / 'src'
        if manifest_root.is_dir():
            for path in sorted(manifest_root.glob('*/AndroidManifest.xml')):
                manifests[str(path.relative_to(app))] = path.read_text(encoding='utf-8')
        if not gradle_path.is_file():
            errors.append(f'{product}: missing Android application Gradle file')
        else:
            product_errors = android_product_errors(
                product,
                gradle_path.read_text(encoding='utf-8'),
                manifests,
            )
            errors.extend(product_errors)
            matches = re.findall(
                r'applicationId\s*=\s*"([^"]+)"',
                gradle_path.read_text(encoding='utf-8'),
            )
            if len(matches) == 1:
                application_ids[product] = matches[0]

        ios = app / 'ios'
        runner = ios / 'Runner'
        if runner.is_dir():
            for path in sorted(runner.glob('*.entitlements')):
                errors.extend(ios_entitlement_errors(product, path.name, path.read_bytes()))
        project = ios / 'Runner.xcodeproj' / 'project.pbxproj'
        if project.is_file():
            project_text = project.read_text(encoding='utf-8')
            errors.extend(ios_bundle_errors(product, project_text))
            errors.extend(ios_project_errors(product, project_text))

        web_core = app / 'lib' / 'web_core.dart'
        if not web_core.is_file():
            errors.append(f'{product}: missing browser core adapter')
        else:
            errors.extend(web_core_errors(product, web_core.read_text(encoding='utf-8')))
        sw = app / 'web' / 'sw.js'
        if not sw.is_file():
            errors.append(f'{product}: missing browser service worker')
        else:
            errors.extend(web_service_worker_errors(product, sw.read_text(encoding='utf-8')))

    duplicates = sorted({id_ for id_ in application_ids.values() if list(application_ids.values()).count(id_) > 1})
    if duplicates:
        errors.append(f'duplicate Android application ids across products: {duplicates}')
    own_server = root / 'apps' / 'wellness' / 'lib' / 'own_server.dart'
    if own_server.is_file():
        errors.extend(wellness_own_server_errors(own_server.read_text(encoding='utf-8')))
    else:
        errors.append('wellness: missing own-server vault naming source')
    return errors


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', type=Path, default=Path(__file__).resolve().parents[1])
    args = parser.parse_args()
    errors = check_tree(args.root)
    for error in errors:
        print(error)
    if not errors:
        print('cross-product isolation static contracts passed for 9 products')
    return int(bool(errors))


if __name__ == '__main__':
    raise SystemExit(main())
