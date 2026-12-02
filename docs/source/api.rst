.. py:module:: jntajis

------------------------------------
JNTA converter functions and classes 
------------------------------------

.. py:class:: ConversionMode

    Specifies the encoding conversion mode.

    .. py:attribute:: SISO

        Instructs it to encode the given string into JIS X 0213 with the shift bytes ``\x0f`` (SI) and ``\x0e`` (SO) selecting the extended plane (men 2) and the primary plane (men 1) respectively. Note that this is the reverse of the ISO 2022 convention, where SO shifts out to the alternate set.

    .. py:attribute:: MEN1

        Instructs it to encode the given string into JIS X 0213 characters designated in the primary plane, which would theoretically contain all the JIS X 0208 level 1 and 2 characters in addition to some level 3 and 4 characters.  Characters belonging to the extended plane will result in conversion failure.

    .. py:attribute:: JISX0208

        Instructs it to encode the given string into JIS X 0208 level 1 and 2 characters.  Non-0208 characters will result in conversion failure.

    .. py:attribute:: JISX0208_TRANSLIT

        Instructs it to encode the given string into JIS X 0208 level 1 and 2 characters.  Non-0208 characters will be tried the transliteration against.

.. py:function:: jnta_encode(encoding, in_, conv_mode)

    Encode a given Unicode string into JIS X 0208:1997 / JIS X 0213:2012.

    :param str encoding: The encoding name that is to appear in ``UnicodeEncodeError``.
    :param str in_: The string to encode.
    :param int conv_mode: The conversion mode. For the possible values, refer to :py:class:`ConversionMode`.
    :return: The encoded JIS character sequence.

.. py:function:: jnta_decode(encoding, in_, conv_mode=ConversionMode.SISO, replacement=None)

    Decode a given JIS character sequence into a Unicode string.

    ``conv_mode`` gives the conversion mode that ``in_`` is expected to have been encoded with, and the input is validated accordingly:

    * :py:attr:`ConversionMode.SISO`: the plane selection bytes are honored; ``\x0f`` selects the extended plane (men 2) and ``\x0e`` the primary plane (men 1). Decoding starts in the primary plane.
    * :py:attr:`ConversionMode.MEN1`: only the primary plane is accepted, and the plane selection bytes are rejected.
    * :py:attr:`ConversionMode.JISX0208`: in addition, characters that are not part of JIS X 0208 are rejected.
    * :py:attr:`ConversionMode.JISX0208_TRANSLIT`: as with ``MEN1``, but JIS X 0213 characters are decoded into their transliterated forms.

    Reserved codes, which have no corresponding Unicode character, are decoded into ``replacement`` if it is given. Any other malformed or rejected input always raises ``UnicodeDecodeError``.

    :param str encoding: The encoding name that is to appear in ``UnicodeDecodeError``.
    :param bytes in_: The encoded JIS characters.
    :param ConversionMode conv_mode: The conversion mode.
    :param Optional[str] replacement: The string to substitute for reserved codes, or ``None`` to raise ``UnicodeDecodeError`` for them.
    :return: The decoded Unicode string.

.. py:class:: IncrementalEncoder(encoding, conv_mode)

    An ``IncrementalEncoder`` implementation.

    For the description of each method, please see the `Python's codec documentation <https://docs.python.org/3/library/codecs.html#codecs.IncrementalEncoder>`_.

    :param str encoding: The encoding name that is to appear in ``UnicodeEncodeError``.
    :param int conv_mode: The conversion mode. For the possible values, refer to :py:class:`ConversionMode`.

    .. py:method:: encode(in_, final)

    .. py:method:: reset()

    .. py:method:: getstate()

    .. py:method:: setstate(state)


-------------------------
Transliteration functions
-------------------------

Transliteration based on the MJ character table and MJ shrink conversion map
----------------------------------------------------------------------------

The MJ character table (*MJ文字一覧表*) defines a vast set of Kanji (*漢字*) characters used in information processing of Japanese texts initially developed by Information-technology Promotion Agency.

The MJ shrink conversion map (*MJ縮退マップ*) was also developed alongside for the sake of interoperability between MJ-aware systems and systems based on Unicode, which is used to transliterate complex, less-frequently-used character variants to commonly-used, more-used ones. It defines four different transliteration scheme, and you can specify any combinations of those by the flags defined in :py:class:`MJShrinkSchemeCombo`.

.. py:class:: MJShrinkSchemeCombo

    Stores constants that specify the transliteration scheme.

    .. py:attribute:: JIS_INCORPORATION_UCS_UNIFICATION_RULE

        Instructs it to transliterate the given characters according to JIS incorporation and UCS unification rule (a.k.a. *JIS包摂規準・UCS統合規則*) if applicable.

    .. py:attribute:: INFERENCE_BY_READING_AND_GLYPH

        Instructs it to transliterate the given characters according to the CITPC-defined rule based on analogy from readings and glyphs of characters (*読み・字形による類推*.)

    .. py:attribute:: MOJ_NOTICE_582

        Instructs it to transliterate the given characters according to the appendix table proposed in Japan Ministry of Justice (MOJ) notice no. 582 (*法務省告示582号別表第四*.)

    .. py:attribute:: MOJ_FAMILY_REGISTER_ACT_RELATED_NOTICE

        Instructs it to transliterate the given characters according to the Family Register Act (戸籍法) and related MOJ notices (*法務省戸籍法関連通達・通知*.)

    .. py:attribute:: INCLUDE_VARIANTS

        Not a scheme but a flag.  Several MJ glyphs can share a code point, but a character without a variation selector stands for one of them: the glyph whose *実装したUCS* is that character.  By default, only that glyph's shrink mappings are used.  With this flag, the shrink mappings of all the MJ glyphs that correspond to the character are taken into account as well.

        .. code-block:: python

            family = jntajis.MJShrinkSchemeCombo.MOJ_FAMILY_REGISTER_ACT_RELATED_NOTICE
            jntajis.mj_shrink_candidates("寿", family)  # ["寿"]
            jntajis.mj_shrink_candidates("寿", family | jntajis.MJShrinkSchemeCombo.INCLUDE_VARIANTS)  # ["壽", "寿"]

        Data that went through a plain code point, such as names in a database, may have lost which glyph was meant.  To match it against 戸籍 data, you probably want this flag.

.. py:function:: mj_shrink_candidates(in_, combo, limit=100)

    :param str in_: The string to transliterate.
    :param int combo: The transliteration scheme to use. Specify any combination of the members in :py:class:`MJShrinkSchemeCombo`.
    :param int limit: Maximum number of candidates to return.  Specifying a negative number allows it to calculate all possible combinations, which may end up with memory exhaustion.
    :return: The list of possible transliteration forms built from the cartesian product of candidates for each character.


Transliteration based on NTA shrink mappings
--------------------------------------------

.. py:function:: jnta_shrink_translit(in_, replacement="\ufffd", passthrough=False)

    Transliterate a Unicode string according to the NTA shrink mappings.

    :param str in_: The string to transliterate.
    :param str replacement: The characters that will be placed when the transliteration is not feasible.
    :param bool passthrough: Instructs the transliterator to put the input character occurrence as is when the character does not exist in the mappings, instead of placing the replacement characters.
    :return: The transliterated characters.
