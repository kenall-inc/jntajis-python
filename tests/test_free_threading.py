import subprocess
import sys
import sysconfig
import threading

import pytest

import jntajis

free_threaded = pytest.mark.skipif(
    not sysconfig.get_config_var("Py_GIL_DISABLED"),
    reason="requires a free-threaded build of CPython",
)

N_THREADS = 8
N_ITERATIONS = 200


def run_concurrently(fn):
    barrier = threading.Barrier(N_THREADS)
    errors = []

    def worker():
        try:
            barrier.wait()
            for _ in range(N_ITERATIONS):
                fn()
        except BaseException as e:  # noqa: B036
            errors.append(e)

    threads = [threading.Thread(target=worker) for _ in range(N_THREADS)]
    for t in threads:
        t.start()
    for t in threads:
        t.join()
    if errors:
        raise errors[0]


@free_threaded
def test_import_keeps_gil_disabled():
    # Importing a module that doesn't declare Py_mod_gil re-enables the GIL.
    out = subprocess.run(
        [
            sys.executable,
            "-X",
            "gil=0",
            "-W",
            "error::RuntimeWarning",
            "-c",
            "import sys, jntajis; print(sys._is_gil_enabled())",
        ],
        check=True,
        capture_output=True,
        text=True,
    )
    # -X gil=0 only forces the setting; check the default behaviour too.
    out_default = subprocess.run(
        [
            sys.executable,
            "-W",
            "error::RuntimeWarning",
            "-c",
            "import sys, jntajis; print(sys._is_gil_enabled())",
        ],
        check=True,
        capture_output=True,
        text=True,
    )
    assert out.stdout.strip() == "False"
    assert out_default.stdout.strip() == "False"


def test_concurrent_module_functions():
    def compute():
        return (
            jntajis.jnta_encode("jis", "高橋", jntajis.ConversionMode.JISX0208_TRANSLIT),
            jntajis.jnta_decode("jis", b"\x39\x62\x36\x36"),
            jntajis.jnta_shrink_translit("髙橋"),
            jntajis.mj_shrink_candidates("髙橋", jntajis.MJShrinkSchemeCombo(15)),
        )

    expected = compute()
    assert expected[1] == "高橋"

    def fn():
        assert compute() == expected

    run_concurrently(fn)


def test_concurrent_shared_incremental_encoder():
    # Sharing one encoder across threads yields unspecified output, but must
    # never corrupt memory (e.g. overrun the lookahead buffer).
    enc = jntajis.IncrementalEncoder("jis", jntajis.ConversionMode.SISO)

    def fn():
        try:
            enc.encode("か゚か゚", False)
            enc.encode("あ", True)
        except UnicodeEncodeError:
            pass
        enc.setstate(enc.getstate())
        enc.reset()

    run_concurrently(fn)
