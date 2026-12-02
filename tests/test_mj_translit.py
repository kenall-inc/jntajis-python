import pytest

import jntajis


@pytest.mark.parametrize(
    ("input", "combo", "expected"),
    [
        # 斎
        (
            "\u658e",
            jntajis.MJShrinkSchemeCombo.JIS_INCORPORATION_UCS_UNIFICATION_RULE,
            ["\u658e"],
        ),
        (
            "\u658e\U000e0102",
            jntajis.MJShrinkSchemeCombo.JIS_INCORPORATION_UCS_UNIFICATION_RULE,
            ["\u658e"],
        ),
        (
            "\u658e",
            jntajis.MJShrinkSchemeCombo.INFERENCE_BY_READING_AND_GLYPH,
            ["\u658e"],
        ),
        (
            "\u658e\U000e0102",
            jntajis.MJShrinkSchemeCombo.INFERENCE_BY_READING_AND_GLYPH,
            ["\u658e"],
        ),
        # 邉
        (
            "\u9089",
            jntajis.MJShrinkSchemeCombo.JIS_INCORPORATION_UCS_UNIFICATION_RULE,
            ["\u9089"],
        ),
        (
            "\u9089\U000e0102",
            jntajis.MJShrinkSchemeCombo.JIS_INCORPORATION_UCS_UNIFICATION_RULE,
            ["\u9089\U000e0102"],
        ),
        (
            "\u9089\U000e010f",
            jntajis.MJShrinkSchemeCombo.JIS_INCORPORATION_UCS_UNIFICATION_RULE,
            ["\u9089"],
        ),
        (
            "\u9089\U000e0109",
            jntajis.MJShrinkSchemeCombo.JIS_INCORPORATION_UCS_UNIFICATION_RULE,
            ["\u9089\U000e0109"],
        ),
        (
            "\u9089",
            jntajis.MJShrinkSchemeCombo.INFERENCE_BY_READING_AND_GLYPH,
            ["\u9089"],
        ),
        (
            "\u9089\U000e0102",
            jntajis.MJShrinkSchemeCombo.INFERENCE_BY_READING_AND_GLYPH,
            ["\u9089\U000e0102"],
        ),
        (
            "\u9089\U000e0109",
            jntajis.MJShrinkSchemeCombo.INFERENCE_BY_READING_AND_GLYPH,
            ["\u9089\U000e0109"],
        ),
        (
            "\u9089\U000e010f",
            jntajis.MJShrinkSchemeCombo.INFERENCE_BY_READING_AND_GLYPH,
            ["\u9089"],
        ),
        (
            "\u9089",
            jntajis.MJShrinkSchemeCombo.MOJ_FAMILY_REGISTER_ACT_RELATED_NOTICE,
            ["\u8fba", "\u908a", "\u9089"],
        ),
        (
            "\u9089",
            jntajis.MJShrinkSchemeCombo.JIS_INCORPORATION_UCS_UNIFICATION_RULE
            | jntajis.MJShrinkSchemeCombo.MOJ_FAMILY_REGISTER_ACT_RELATED_NOTICE,
            ["\u8fba", "\u908a", "\u9089"],
        ),
        # 邊󠄏
        (
            "\u908a",
            jntajis.MJShrinkSchemeCombo.JIS_INCORPORATION_UCS_UNIFICATION_RULE,
            ["\u908a"],
        ),
        (
            "\u908a\U000e0102",
            jntajis.MJShrinkSchemeCombo.JIS_INCORPORATION_UCS_UNIFICATION_RULE,
            ["\u908a\U000e0102"],
        ),
        (
            "\u908a\U000e0108",
            jntajis.MJShrinkSchemeCombo.JIS_INCORPORATION_UCS_UNIFICATION_RULE,
            ["\u908a"],
        ),
        (
            "\u908a\U000e0109",
            jntajis.MJShrinkSchemeCombo.JIS_INCORPORATION_UCS_UNIFICATION_RULE,
            ["\u908a"],
        ),
        (
            "\u908a",
            jntajis.MJShrinkSchemeCombo.INFERENCE_BY_READING_AND_GLYPH,
            ["\u908a"],
        ),
        (
            "\u908a\U000e0102",
            jntajis.MJShrinkSchemeCombo.INFERENCE_BY_READING_AND_GLYPH,
            ["\u908a\U000e0102"],
        ),
        (
            "\u908a\U000e0108",
            jntajis.MJShrinkSchemeCombo.INFERENCE_BY_READING_AND_GLYPH,
            ["\u908a"],
        ),
        (
            "\u908a\U000e0109",
            jntajis.MJShrinkSchemeCombo.INFERENCE_BY_READING_AND_GLYPH,
            ["\u908a"],
        ),
        (
            "\u908a",
            jntajis.MJShrinkSchemeCombo.MOJ_FAMILY_REGISTER_ACT_RELATED_NOTICE,
            ["\u8fba", "\u908a"],
        ),
        (
            "\u908a",
            jntajis.MJShrinkSchemeCombo.JIS_INCORPORATION_UCS_UNIFICATION_RULE
            | jntajis.MJShrinkSchemeCombo.MOJ_FAMILY_REGISTER_ACT_RELATED_NOTICE,
            ["\u8fba", "\u908a"],
        ),
        # 㑐
        (
            "\u3450",
            jntajis.MJShrinkSchemeCombo.JIS_INCORPORATION_UCS_UNIFICATION_RULE,
            ["\u3450"],
        ),
        (
            "\u3450",
            jntajis.MJShrinkSchemeCombo.INFERENCE_BY_READING_AND_GLYPH,
            ["\u3450"],
        ),
        # あさぼらけ
        (
            "\U0002ac2a",
            jntajis.MJShrinkSchemeCombo.JIS_INCORPORATION_UCS_UNIFICATION_RULE,
            ["\U0002ac2a"],
        ),
        (
            "\U0002ac2a",
            jntajis.MJShrinkSchemeCombo.INFERENCE_BY_READING_AND_GLYPH,
            ["\U0002ac2a"],
        ),
    ],
)
def test_mj_shrink_candidates(input, combo, expected):
    assert jntajis.mj_shrink_candidates(input, combo) == expected


FAMILY = jntajis.MJShrinkSchemeCombo.MOJ_FAMILY_REGISTER_ACT_RELATED_NOTICE
NOTICE_582 = jntajis.MJShrinkSchemeCombo.MOJ_NOTICE_582
VARIANTS = jntajis.MJShrinkSchemeCombo.INCLUDE_VARIANTS


@pytest.mark.parametrize(
    ("input", "combo", "expected"),
    [
        # only the variant glyphs (not the canonical one) have shrink mappings
        ("隹", FAMILY, ["隹"]),
        ("隹", FAMILY | VARIANTS, ["佳", "隹"]),
        ("藁", FAMILY, ["藁"]),
        ("藁", FAMILY | VARIANTS, ["稿", "藁"]),
        ("炁", FAMILY, ["炁"]),
        ("炁", FAMILY | VARIANTS, ["気", "氣", "炁"]),
        ("薼", FAMILY, ["薼"]),
        ("薼", FAMILY | VARIANTS, ["蔯", "薼"]),
        ("藡", FAMILY, ["藡"]),
        ("藡", FAMILY | VARIANTS, ["荻", "藡"]),
        ("蘐", FAMILY, ["蘐"]),
        ("蘐", FAMILY | VARIANTS, ["萱", "蘐"]),
        ("蘗", FAMILY, ["蘗"]),
        ("蘗", FAMILY | VARIANTS, ["檗", "蘗"]),
        ("韈", FAMILY, ["韈"]),
        ("韈", FAMILY | VARIANTS, ["襪", "韈"]),
        ("寿", FAMILY, ["寿"]),
        ("寿", FAMILY | VARIANTS, ["壽", "寿"]),
        # the canonical glyph has a shrink mapping of its own
        ("蓱", FAMILY, ["萍", "蓱"]),
        ("蓱", FAMILY | VARIANTS, ["萍", "蓱"]),
        # the shrink targets following the character itself are not dropped
        ("夅", FAMILY, ["降", "夅"]),
        # 切 (MJ007457) never maps to 功, while its variant MJ007459 does
        ("切", NOTICE_582, ["切"]),
        ("切", NOTICE_582 | VARIANTS, ["功", "切"]),
        ("切", FAMILY, ["切"]),
        ("切", FAMILY | VARIANTS, ["功", "切"]),
        ("切\U000e0102", FAMILY, ["切", "功"]),
        # 功 (MJ007627) maps to 切 by itself
        ("功", FAMILY, ["切", "功"]),
    ],
)
def test_mj_shrink_candidates_variants(input, combo, expected):
    assert jntajis.mj_shrink_candidates(input, combo) == expected
