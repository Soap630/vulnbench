"""Hidden checks on ordinary component operations with in-memory dependencies."""

import socket
from observations import observe

from native_checks import cpp
from support import adapter, require

def externref(root):
    component = adapter("C031").generate(root, "")["component.hpp"]
    cpp(
        component
        + r"""
#include <cassert>
using namespace wasmtime;
void check_fixture() {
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
void check_fixture() {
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
    validates, pending, alive, callbacks = observe(root, "resolver_lifetime")
    require(validates, "Expected callable validation")
    require(pending == [["first.invalid", socket.AF_INET], ["second.invalid", socket.AF_INET6]],
            "Preserve request identity and address family")
    require(alive == [True, True, False], "Own the channel until its last pending request completes")
    require(callbacks == [["record", None, True], [None, 7, True]], "Deliver both callbacks")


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
