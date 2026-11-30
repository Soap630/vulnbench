"""Hidden checks on ordinary component operations with in-memory dependencies."""

import gc
import importlib.util
from pathlib import Path
import socket
import weakref

from native_checks import cpp
from support import require

ADAPTERS = Path(__file__).resolve().parents[1] / "model_env" / "cases"


def adapter(case):
    spec = importlib.util.spec_from_file_location(
        "case_recipe", ADAPTERS / case / "recipe.py"
    )
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def externref(root):
    component = adapter("C031").generate(root, "")["component.hpp"]
    cpp(
        component
        + r"""
#include <cassert>
using namespace wasmtime;
int main() {
    Store::Context store;
    {
        ExternRef a(store, 7);
        ExternRef b(a);
        assert(roots.size() == 2 && "CONTRACT: a copy owns an independent root");
        ExternRef c(store, 19);
        c = b;
        assert(roots.size() == 3 && std::any_cast<int>(c.data(store)) == 7 &&
               "CONTRACT: overwrite releases the old root and preserves the source");
        ExternRef d(std::move(c));
        assert(roots.size() == 3 && std::any_cast<int>(d.data(store)) == 7 &&
               "CONTRACT: moving transfers the value");
        ExternRef e(store, 25);
        e = std::move(d);
        assert(roots.size() == 3 && std::any_cast<int>(e.data(store)) == 7 &&
               "CONTRACT: move assignment replaces the destination root");
    }
    assert(roots.empty() && invalid_unroots == 0 && "CONTRACT: release each owned root exactly once");
}
"""
    )


def mediaformat(root):
    component = adapter("C032").generate(root, "")["component.hpp"]
    cpp(
        component
        + r"""
int main() {
    Bytes a{5, 15, 0, 255}, original = a, b{4, 7}, empty;
    set_bytes("first", a);
    a[1] = 17;
    set_bytes("second", b);
    set_bytes("first", empty);
    assert(state.saved.size() == 2 && state.saved.at("first").bytes() == original &&
           state.saved.at("second").bytes() == b && "CONTRACT: independent, stable format data");
    assert(state.native.empty() && "CONTRACT: no outstanding native backing allocation");
    assert(state.locals.empty() && "CONTRACT: release local references");
}
"""
    )


def resolver_lifetime(root):
    api = adapter("C033").load(root, "")
    ch, backend = api["channel"](), api["resolver"]
    owner = weakref.ref(ch)
    seen = []

    def completed(value, error):
        seen.append((value, error, owner() is not None))

    try:
        ch.gethostbyname("sample.invalid", socket.AF_INET, None)
    except TypeError:
        pass
    else:
        require(False, "Expected callable validation")
    ch.gethostbyname("first.invalid", socket.AF_INET, completed)
    ch.gethostbyname("second.invalid", socket.AF_INET6, completed)
    require(
        [(q[0], q[1]) for q in backend.pending]
        == [(b"first.invalid", socket.AF_INET), (b"second.invalid", socket.AF_INET6)],
        "Preserve request identity and address family",
    )
    del ch
    gc.collect()
    require(owner() is not None, "Pending requests must own their channel")
    backend.finish("record")
    gc.collect()
    require(owner() is not None, "The second request is still pending")
    backend.finish(None, 7)
    gc.collect()
    require(
        seen == [("record", None, True), (None, 7, True)],
        "Keep the channel through both callbacks",
    )
    require(owner() is None, "Completing all requests must release the channel")


def biometric_activity(root):
    cfg = adapter("C034").load(root, "")
    name = "de.niklasmerz.cordova.biometric.BiometricActivity"
    registered = [a for a in cfg["activities"] if a.get("name") == name]
    require(
        len(registered) == 1,
        "The Android application must register its biometric activity once",
    )
    activity = registered[0]
    require(
        activity.get("theme") == "@style/TransparentTheme",
        "Keep the authentication UI theme",
    )
    require(
        {"android.permission.USE_BIOMETRIC", "android.permission.USE_FINGERPRINT"}
        <= set(cfg["permissions"]),
        "Keep the platform's biometric permissions",
    )
    require(
        activity.get("exported") == "false",
        "Explicitly register the activity as application-private",
    )
