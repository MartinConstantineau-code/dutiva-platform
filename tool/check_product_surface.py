#!/usr/bin/env python3
"""Proves an app's generated-bridge calls are real in its product build.

Most apps still use flutter_rust_bridge's monolithic Dart surface, so the
compiler cannot catch a call into another product's typed stub. Library, Careers, Press, Sentinel, Ops, Invest, Wellness and HR have their own generated product surfaces (ADR-0031); this check
also proves their apps no longer import the monolithic bridge. This is the
static release-build check behind tool/check_product_features.sh.
"""
import os
import re
import sys

PRODUCTS = "invest wellness hr careers press ops sentinel library".split()
CORE = "packages/dutiva_bridge/rust/src/api/core.rs"
PRODUCT_MODULES = {
    "library": "packages/dutiva_bridge/rust/src/api/library.rs",
    "careers": "packages/dutiva_bridge/rust/src/api/careers.rs",
    "press": "packages/dutiva_bridge/rust/src/api/press.rs",
    "sentinel": "packages/dutiva_bridge/rust/src/api/sentinel.rs",
    "ops": "packages/dutiva_bridge/rust/src/api/ops.rs",
    "invest": "packages/dutiva_bridge/rust/src/api/invest.rs",
    "wellness": "packages/dutiva_bridge/rust/src/api/wellness.rs",
    "hr": "packages/dutiva_bridge/rust/src/api/hr.rs",
}


def camel(snake):
    parts = snake.split("_")
    return parts[0] + "".join(p.capitalize() for p in parts[1:])


def bridge_availability():
    text = open(CORE).read()
    available = {}
    method = re.compile(r"((?:\s*#\[[^\n]+\]\n)*)\s*pub fn ([a-z0-9_]+)\s*\(")
    for match in method.finditer(text):
        attrs, name = match.groups()
        if "cfg(not(" in attrs:
            continue
        if "cfg(" in attrs:
            products = set(re.findall(r'feature = "(invest|wellness|hr|careers|press|ops|sentinel|library)"', attrs))
            if 'feature = "preview"' in attrs:
                products.add("preview-required")
        else:
            products = set(PRODUCTS)
        available.setdefault(name, set()).update(products)
    # Generated product surfaces are separate from the monolith (ADR-0031).
    # Every method in a product module is real for that product.
    for product, path in PRODUCT_MODULES.items():
        if os.path.exists(path):
            text = open(path).read()
            for match in method.finditer(text):
                name = match.group(2)
                available.setdefault(name, set()).add(product)
    return {camel(name): products for name, products in available.items()}


def app_bridge_calls(app):
    calls = set()
    core_port = f"apps/{app}/lib/core_port.dart"
    if os.path.exists(core_port):
        text = open(core_port).read()
        calls.update(re.findall(r"_core\.([a-z][A-Za-z0-9]*)\s*\(", text))
    for root, _, files in os.walk(f"apps/{app}/lib"):
        for filename in files:
            if filename.endswith(".dart"):
                text = open(os.path.join(root, filename)).read()
                calls.update(re.findall(r"(?:DutivaCore|LibraryCore|CareersCore|PressCore|SentinelCore|OpsCore|InvestCore|WellnessCore|HrCore)\.([a-z][A-Za-z0-9]*)\s*\(", text))
    return calls


def main():
    os.chdir(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    availability = bridge_availability()
    failures = []
    for app in PRODUCTS:
        if app in PRODUCT_MODULES:
            sources = []
            for root, _, files in os.walk(f"apps/{app}/lib"):
                for filename in files:
                    if filename.endswith(".dart"):
                        sources.append(open(os.path.join(root, filename)).read())
            joined = "\n".join(sources)
            if "package:dutiva_bridge/dutiva_bridge.dart" in joined:
                failures.append(f"{app}: still imports the monolithic bridge")
            if f"package:dutiva_bridge/{app}.dart" not in joined:
                failures.append(f"{app}: does not import its product bridge")
        for call in sorted(app_bridge_calls(app)):
            products = availability.get(call)
            if products is None:
                failures.append(f"{app}: {call} was not found in the bridge surface")
                continue
            if app in products:
                continue
            # Preview constructors are intentionally debug-only and are
            # checked by the feature compilation checks, not this release scan.
            if "preview-required" in products:
                continue
            failures.append(f"{app}: {call} is only real for {sorted(products)}")
    if failures:
        print("check_product_surface: typed-stub reachability errors", file=sys.stderr)
        for failure in failures:
            print(f"  {failure}", file=sys.stderr)
        return 1
    print("check_product_surface: every app's release bridge calls stay inside its product")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
