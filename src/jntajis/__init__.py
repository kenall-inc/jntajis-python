"""
A fast character conversion and transliteration library based on
the scheme defined for Japan National Tax Agency (国税庁) 's
corporate number (法人番号) system.

This library makes use of the data from the following entities:

* JIS shrink conversion map (国税庁: JIS縮退マップ)

    Published by: National Tax Agency
    Author: unknown
    Source: https://www.houjin-bangou.nta.go.jp/download/
    Copyright / license: public domain? (needs to be clarified.)

* MJ character table (文字情報技術促進協議会: MJ文字一覧表)

    Published by: Character Information Technology Promotion
                  Council (CITPC)
    Author: Information-technology Promotion Agency (IPA)
    Source: https://moji.or.jp/mojikiban/mjlist/
    Copyright / license: CC BY-SA 2.1 JP

* MJ shrink conversion map (文字情報技術促進協議会: MJ縮退マップ)
    Published by: Character Information Technology Promotion
                  Council (CITPC)
    Author: Information-technology Promotion Agency (IPA)
    Source: https://moji.or.jp/mojikiban/map/
    Copyright / license: CC BY-SA 2.1 JP

"""

import enum

try:
    from ._jntajis import (
        IncrementalEncoder,
        TransliterationError,
        jnta_decode,
        jnta_encode,
        jnta_shrink_translit,
        mj_shrink_candidates,
    )
    from ._version import __version__, __version_tuple__
except ImportError:
    pass


__all__ = [
    "__version__",
    "__version_tuple__",
    "IncrementalEncoder",
    "TransliterationError",
    "jnta_encode",
    "jnta_decode",
    "jnta_shrink_translit",
    "mj_shrink_candidates",
    "ConversionMode",
    "MJShrinkScheme",
    "MJShrinkSchemeCombo",
]


class ConversionMode(enum.IntEnum):
    SISO = 0
    """
    Instructs the encoder to encode the given string into JIS X 0213 with the
    shift bytes ``\x0f`` (SI) and ``\x0e`` (SO) selecting the extended plane
    (men 2) and the primary plane (men 1) respectively. Note that this is the
    reverse of the ISO 2022 convention, where SO shifts out to the alternate set.
    """
    MEN1 = 1
    """
    Instructs the encoder to encode the given string into JIS X 0213 characters
    designated in the primary plane, which would theoretically contain JIS X
    0208 level 1 and 2 characters.  Characters belonging to the extended plane
    will result in conversion failure.
    """
    JISX0208 = 2
    """
    Instructs it to encode the given string into JIS X 0208 level 1 and 2
    characters.  Non-0208 characters will result in conversion failure.
    """
    JISX0208_TRANSLIT = 3
    """
    Instructs it to encode the given string into JIS X 0208 level 1 and 2
    characters.  Non-0208 characters will be tried the transliteration against.
    """


class MJShrinkScheme(enum.IntEnum):
    JIS_INCORPORATION_UCS_UNIFICATION_RULE = 0
    INFERENCE_BY_READING_AND_GLYPH = 1
    MOJ_NOTICE_582 = 2
    MOJ_FAMILY_REGISTER_ACT_RELATED_NOTICE = 3


class MJShrinkSchemeCombo(enum.IntFlag):
    JIS_INCORPORATION_UCS_UNIFICATION_RULE = 1
    """
    Instructs it to transliterate the given characters according to JIS
    incorporation and UCS unification rule (a.k.a. JIS包摂規準・UCS統合規則)
    if applicable.
    """
    INFERENCE_BY_READING_AND_GLYPH = 2
    """
    Instructs it to transliterate the given characters according to the
    CITPC-defined rule based on analogy from readings and glyphs of characters
    (読み・字形による類推.)
    """
    MOJ_NOTICE_582 = 4
    """
    Instructs it to transliterate the given characters according to the
    appendix table proposed in Japan Ministry of Justice (MOJ) notice no. 582
    (法務省告示582号別表第四.)
    """
    MOJ_FAMILY_REGISTER_ACT_RELATED_NOTICE = 8
    """
    Instructs it to transliterate the given characters according to the
    Family Register Act (戸籍法) and related MOJ notices
    (法務省戸籍法関連通達・通知.)
    """
    INCLUDE_VARIANTS = 16
    """
    Not a scheme but a flag.  A character without a variation selector
    normally stands for its canonical MJ glyph alone (the one whose
    実装したUCS is that character).  With this flag, the shrink mappings of
    all the MJ glyphs that correspond to the character are taken into
    account as well.
    """
