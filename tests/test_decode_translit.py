import pytest

import jntajis


@pytest.mark.parametrize(
    ("expected", "input"),
    [
        ("", b""),
        ("橋", b"66"),
        # mixes 2-byte and 4-byte kind characters, and a combining sequence
        ("橋𠮟か゚", b"66OT$w"),
        ("Ａ𠮟", b"#AOT"),
    ],
)
def test_decode(expected, input):
    assert jntajis.jnta_decode("jis", input) == expected


@pytest.mark.parametrize(
    ("expected", "input"),
    [
        # \x0f selects the extended plane (men 2), \x0e the primary plane (men 1)
        ("\U00020089", b"\x0f!!\x0e"),
        ("\U00020089", b"\x0f!!"),
        ("橋\U00020089橋", b"66\x0f!!\x0e66"),
        ("橋", b"\x0e66"),
        ("", b"\x0f\x0e"),
    ],
)
def test_decode_siso(expected, input):
    assert jntajis.jnta_decode("jis", input) == expected


@pytest.mark.parametrize(
    "input",
    ["橋\U00020089か\u309a\U00020089\U00020089高", "\U00020089", "Ａ𠮟"],
)
def test_siso_roundtrip(input):
    encoded = jntajis.jnta_encode("jis", input, jntajis.ConversionMode.SISO)
    assert jntajis.jnta_decode("jis", encoded) == input


@pytest.mark.parametrize(
    ("input", "start", "end", "reason"),
    [
        (b"\x7f", 0, 1, "unexpected byte \\x7f"),
        (b"66\x7f", 2, 3, "unexpected byte \\x7f"),
        # only the first byte is malformed, as \x7f may start another sequence
        (b"6\x7f", 0, 1, "unexpected byte \\x7f after \\x36"),
        (b"66\x30", 2, 3, "incomplete multibyte character"),
        (
            b"!!\x22\x31",
            2,
            4,
            "JIS character 1-2-17 does not have a corresponding unicode codepoint",
        ),
        (
            b"\x0f\x22\x21",
            1,
            3,
            "JIS character 2-2-1 does not have a corresponding unicode codepoint",
        ),
    ],
)
def test_decode_error(input, start, end, reason):
    with pytest.raises(UnicodeDecodeError) as excinfo:
        jntajis.jnta_decode("jis", input)
    e = excinfo.value
    assert (e.encoding, e.object, e.start, e.end, e.reason) == ("jis", input, start, end, reason)


@pytest.mark.parametrize(
    ("expected", "input", "mode"),
    [
        ("橋\U00020089橋", b"66\x0f!!\x0e66", jntajis.ConversionMode.SISO),
        ("橋", b"66", jntajis.ConversionMode.MEN1),
        ("＇", b"\x22\x2f", jntajis.ConversionMode.MEN1),
        ("橋", b"66", jntajis.ConversionMode.JISX0208),
        ("橋", b"66", jntajis.ConversionMode.JISX0208_TRANSLIT),
        # JIS X 0213 characters decode to their transliterated forms
        ("（", b"\x22\x56", jntajis.ConversionMode.JISX0208_TRANSLIT),
        ("｟", b"\x22\x56", jntajis.ConversionMode.MEN1),
    ],
)
def test_decode_mode(expected, input, mode):
    assert jntajis.jnta_decode("jis", input, mode) == expected


@pytest.mark.parametrize(
    ("input", "mode", "start", "end", "reason"),
    [
        # shift bytes are only valid in SISO mode
        (b"66\x0e66", jntajis.ConversionMode.MEN1, 2, 3, "unexpected byte \\x0e"),
        (b"\x0f!!", jntajis.ConversionMode.JISX0208, 0, 1, "unexpected byte \\x0f"),
        (b"\x0e66", jntajis.ConversionMode.JISX0208_TRANSLIT, 0, 1, "unexpected byte \\x0e"),
        (
            b"66\x22\x2f",
            jntajis.ConversionMode.JISX0208,
            2,
            4,
            "JIS character 1-2-15 is not part of JIS X 0208",
        ),
    ],
)
def test_decode_mode_error(input, mode, start, end, reason):
    with pytest.raises(UnicodeDecodeError) as excinfo:
        jntajis.jnta_decode("jis", input, mode)
    e = excinfo.value
    assert (e.start, e.end, e.reason) == (start, end, reason)


@pytest.mark.parametrize(
    ("expected", "input", "mode", "replacement"),
    [
        ("　?", b"!!\x22\x31", jntajis.ConversionMode.SISO, "?"),
        ("　", b"!!\x22\x31", jntajis.ConversionMode.SISO, ""),
        ("\U0001f600", b"\x0f\x22\x21", jntajis.ConversionMode.SISO, "\U0001f600"),
        ("　�", b"!!\x22\x31", jntajis.ConversionMode.JISX0208, "�"),
    ],
)
def test_decode_reserved_replacement(expected, input, mode, replacement):
    assert jntajis.jnta_decode("jis", input, mode, replacement) == expected


def test_decode_replacement_does_not_cover_malformed_input():
    with pytest.raises(UnicodeDecodeError):
        jntajis.jnta_decode("jis", b"\x7f", replacement="?")
    with pytest.raises(UnicodeDecodeError):
        jntajis.jnta_decode("jis", b"\x22\x2f", jntajis.ConversionMode.JISX0208, "?")


@pytest.mark.parametrize("mode", [-1, 4])
def test_decode_unknown_mode(mode):
    with pytest.raises(ValueError):
        jntajis.jnta_decode("jis", b"66", mode)


@pytest.mark.parametrize(
    ("expected", "input", "replacement", "passthrough"),
    [
        ("", "", "�", False),
        ("�橋", "髙橋", "�", False),
        ("�橋��", "髙橋a\U0001f600", "�", False),
        # the replacement widens the output to the 4-byte kind
        ("\U0001f600橋\U0001f600\U0001f600", "髙橋a\U0001f600", "\U0001f600", False),
        ("a✋b", "a✋b", "?", True),
        ("�叱", "ｱ\U00020b9f", "�", False),
    ],
)
def test_shrink_translit(expected, input, replacement, passthrough):
    assert jntajis.jnta_shrink_translit(input, replacement, passthrough) == expected


def test_shrink_translit_empty_replacement():
    with pytest.raises(jntajis.TransliterationError):
        jntajis.jnta_shrink_translit("a✋", "")
