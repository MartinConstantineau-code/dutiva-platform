"""Shared browser-harness process startup boundary.

A browser that crashes before its first page has not run product code. Retry
that process-startup failure once on the same disposable profile; every failure
inside the page and every product behavior assertion still fails immediately.
"""


def launch_persistent_context(playwright, browser_name, profile, **kwargs):
    browser_type = getattr(playwright, browser_name)
    try:
        return browser_type.launch_persistent_context(profile, **kwargs)
    except Exception as exc:
        if "Failed to launch the browser process" not in str(exc):
            raise
        print(f"browser startup retried after process launch failure: {browser_name}")
        return browser_type.launch_persistent_context(profile, **kwargs)
