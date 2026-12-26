"""Regression tests for short local account names. No real identifiers are used."""
from unittest.mock import patch
from pathlib import Path
from ipa_privacy import audit, verify, contains_login

def rejected(operation, reason):
    try:
        operation()
    except ValueError as error:
        assert reason in str(error), error
        return
    raise AssertionError(reason)

with patch("ipa_privacy.getpass.getuser", return_value="zx"):
    for content in (b"zx",b"creator: ZX",b"/Users/zx/Library",b"Payload/file-zx.png",
                    b"\x00zx\x00",b"\xffname='zx'\x9a", "姓名zx。".encode(), "user=zx".encode("utf-16le")):
        rejected(lambda: audit(content,1), "build machine login")
    for content in (b"\xfdzx\xaf",b"azxd",b"zzzxxxxx"):
        audit(content,1)
    assert contains_login(b"prefixLongNamesuffix",b"longname")
    for content, rule in [(b"/Users/demo", "local path"),(b"DerivedData/App", "local path"),
                          (b"Bearer "+b"q"*22,"credentials"),(b'{"token":"' + b'q'*19 + b'"}',"embedded login"),
                          (b"@example.edu","possible personal data"),(b"offline-fixture","test content")]:
        rejected(lambda: audit(content,1),rule)
    rejected(lambda: verify(Path("test-zx.ipa")), "build machine login")
print("PASS short and long local account checks, private paths, credentials, archive names and test data")
