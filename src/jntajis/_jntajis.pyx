# cython: language_level=3, cdivision=True, boundscheck=False, wraparound=False, embedsignature=True, freethreading_compatible=True
cimport cython
from libc.stdio cimport snprintf
from libc.stdlib cimport malloc, calloc, free
from libc.string cimport memcpy
from cpython.ref cimport PyObject, Py_INCREF, Py_DECREF

import enum

cdef extern from "./_jntajis.h":
    ctypedef unsigned short uint8_t
    ctypedef unsigned short uint16_t
    ctypedef unsigned int uint32_t
    ctypedef enum JISCharacterClass:
        JISCharacterClass_RESERVED
        JISCharacterClass_KANJI_LEVEL_1
        JISCharacterClass_KANJI_LEVEL_2
        JISCharacterClass_KANJI_LEVEL_3
        JISCharacterClass_KANJI_LEVEL_4
        JISCharacterClass_JISX0208_NON_KANJI
        JISCharacterClass_JISX0213_NON_KANJI
    ctypedef struct ShrinkingTransliterationMapping:
        uint16_t jis
        uint32_t[2] us
        uint32_t[2] sus
        JISCharacterClass class_
        size_t tx_len
        uint16_t[4] tx_jis
        uint32_t[4] tx_us
    ctypedef struct URangeToJISMapping:
        uint32_t start, end
        uint16_t* jis
    ctypedef struct SMUniToJISTuple:
        pass
    const ShrinkingTransliterationMapping[] tx_mappings
    const URangeToJISMapping[] urange_to_jis_mappings
    uint16_t sm_uni_to_jis_mapping(int *state, uint32_t u) nogil
    ctypedef struct UIVSPair:
        uint32_t u
        bint v
        bint sv
        uint8_t s
    ctypedef struct MJMapping:
        uint32_t mj
        uint32_t iu
        UIVSPair[4] v
    ctypedef struct MJShrinkMappingUnicodeSet:
        uint32_t[2] _0
        uint32_t[1] _1
        uint32_t[2] _2
        uint32_t[3] _3
    ctypedef struct MJMappingSet:
        size_t l
        MJMapping[64] ms
    ctypedef struct URangeToMJMappings:
        uint32_t start, end
        const MJMappingSet* mss
    const URangeToMJMappings[] urange_to_mj_mappings
    const MJShrinkMappingUnicodeSet[] mj_shrink_mappings


cdef extern from "Python.h":
    ctypedef int Py_UCS4
    cdef enum PyUnicode_Kind:
        PyUnicode_1BYTE_KIND
        PyUnicode_2BYTE_KIND
        PyUnicode_4BYTE_KIND
    PyUnicode_Kind PyUnicode_KIND(object)
    void* PyUnicode_DATA(object) 
    Py_ssize_t PyUnicode_GET_LENGTH(object)
    Py_UCS4 PyUnicode_READ(int, void*, Py_ssize_t)


cdef extern from "pythoncapi_compat.h":
    # PyUnicodeWriter_Finish() and PyUnicodeWriter_Discard() free the writer;
    # it must not be touched afterwards.
    ctypedef struct PyUnicodeWriter:
        pass
    PyUnicodeWriter* PyUnicodeWriter_Create(Py_ssize_t) except NULL
    void PyUnicodeWriter_Discard(PyUnicodeWriter*)
    int PyUnicodeWriter_WriteChar(PyUnicodeWriter*, Py_UCS4) except -1
    int PyUnicodeWriter_WriteStr(PyUnicodeWriter*, object) except -1
    object PyUnicodeWriter_Finish(PyUnicodeWriter*)

    ctypedef struct PyBytesWriter:
        pass
    PyBytesWriter* PyBytesWriter_Create(Py_ssize_t) nogil
    void PyBytesWriter_Discard(PyBytesWriter*) nogil
    void* PyBytesWriter_GetData(PyBytesWriter*) nogil
    object PyBytesWriter_FinishWithPointer(PyBytesWriter*, void*) nogil
    void* PyBytesWriter_WriteBytes(PyBytesWriter*, void*, void*, Py_ssize_t) nogil
    void* PyBytesWriter_GrowAndUpdatePointer(PyBytesWriter *writer, Py_ssize_t size, void *buf) nogil


ctypedef bint (*jis_put_func)(JNTAJISIncrementalEncoderContext*, uint16_t)


ctypedef struct JNTAJISIncrementalEncoder:
    PyObject* encoding
    uint16_t replacement
    jis_put_func put_jis
    size_t lal
    uint32_t[32] la
    int shift_state
    int state


ctypedef enum JNTAJISError:
    JNTAJISError_Success = 0
    JNTAJISError_MemoryError = 1
    JNTAJISError_AssertionError = 2


ctypedef struct JNTAJISIncrementalEncoderContext:
    JNTAJISIncrementalEncoder* e
    PyBytesWriter* writer
    PyObject* u  # borrow
    PyUnicode_Kind uk
    void* ud
    Py_ssize_t ul
    Py_ssize_t pos
    char* p
    JNTAJISError err


cdef bint lookup_rev_table(uint16_t* pj, uint32_t u) nogil:
    cdef size_t l = sizeof(urange_to_jis_mappings) // sizeof(urange_to_jis_mappings[0])
    cdef size_t s = 0, e = l
    cdef size_t m
    cdef const URangeToJISMapping* mm
    cdef uint16_t jis
    while s < e and e <= l:
        m = (s + e) // 2
        mm = &urange_to_jis_mappings[m]
        if u < mm.start:
            e = m
            continue
        elif u > mm.end:
            s = m + 1
            continue
        if u > mm.end:
            break
        jis = mm.jis[u - mm.start]
        if jis == <uint16_t>-1:
            break
        pj[0] = jis
        return True
    return False


cdef bint jis_put_men_1(JNTAJISIncrementalEncoderContext* ctx, uint16_t c) nogil:
    cdef unsigned int men = c // (94 * 94)
    cdef unsigned int ku = c // 94 % 94
    cdef unsigned int ten = c % 94
    cdef char* p
    if men != 0:
        return False

    p = <char *>PyBytesWriter_GrowAndUpdatePointer(ctx.writer, 2, ctx.p)
    if not p:
        ctx.err = JNTAJISError_MemoryError
        return False
    p[0] = 0x21 +  ku
    p[1] = 0x21 + ten
    p += 2
    ctx.p = p
    return True


cdef bint jis_put_jisx0208(JNTAJISIncrementalEncoderContext* ctx, uint16_t c) nogil:
    if c >= sizeof(tx_mappings) // sizeof(tx_mappings[0]):
        return False
    cdef JISCharacterClass class_ = tx_mappings[c].class_
    cdef char* p
    if (
        class_ == JISCharacterClass_KANJI_LEVEL_1 or
        class_ == JISCharacterClass_KANJI_LEVEL_2 or
        class_ == JISCharacterClass_JISX0208_NON_KANJI
    ):
        p = <char *>PyBytesWriter_GrowAndUpdatePointer(ctx.writer, 2, ctx.p)
        if not p:
            ctx.err = JNTAJISError_MemoryError
            return False
        p[0] = 0x21 + c // 94 % 94
        p[1] = 0x21 + c % 94
        p += 2
        ctx.p = p
        return True
    else:
        return False


cdef bint jis_put_jisx0208_translit(JNTAJISIncrementalEncoderContext* ctx, uint16_t c) nogil:
    if c >= sizeof(tx_mappings) // sizeof(tx_mappings[0]):
        return False
    cdef const ShrinkingTransliterationMapping* m = &tx_mappings[c]
    cdef JISCharacterClass class_ = m.class_
    cdef char* p
    if (
        class_ == JISCharacterClass_KANJI_LEVEL_1 or
        class_ == JISCharacterClass_KANJI_LEVEL_2 or
        class_ == JISCharacterClass_JISX0208_NON_KANJI
    ):
        p = <char *>PyBytesWriter_GrowAndUpdatePointer(ctx.writer, 2, ctx.p)
        if not p:
            ctx.err = JNTAJISError_MemoryError
            return False
        p[0] = 0x21 + c // 94 % 94
        p[1] = 0x21 + c % 94
        p += 2
        ctx.p = p
        return True
    else:
        if m.tx_len > 0:
            p = <char *>PyBytesWriter_GrowAndUpdatePointer(ctx.writer, 2 * m.tx_len, ctx.p)
            if not p:
                ctx.err = JNTAJISError_MemoryError
                return False
            for i in range(m.tx_len):
                c = m.tx_jis[i]
                p[0] = 0x21 + c // 94 % 94
                p[1] = 0x21 + c % 94
                p += 2
            ctx.p = p
            return True
        else:
            return False


cdef object JNTAJISIncrementalEncoderContext_raise(JNTAJISIncrementalEncoderContext* ctx):
    if ctx.err == JNTAJISError_MemoryError:
        raise MemoryError()
    elif ctx.err == JNTAJISError_AssertionError:
        raise AssertionError()


cdef object JNTAJISIncrementalEncoderContext_createUnicodeEncodeError(
    JNTAJISIncrementalEncoderContext* ctx,
    char *reason
):
    return UnicodeEncodeError(
        <object>ctx.e.encoding,
        <object>ctx.u,
        ctx.pos,
        ctx.pos + 1,
        (<bytes>reason).decode("ascii"),
    )


cdef object JNTAJISIncrementalEncoderContext_put_replacement(JNTAJISIncrementalEncoderContext* ctx):
    cdef uint16_t jis = ctx.e.replacement

    if jis == <uint16_t>-1:
        raise JNTAJISIncrementalEncoderContext_createUnicodeEncodeError(
            ctx, "not convertible to JISX0208",
        )
    else:
        if not jis_put_men_1(ctx, jis):
            raise JNTAJISIncrementalEncoderContext_createUnicodeEncodeError(
                ctx, "replacement character is neither convertible to JISX0208",
            )
            

cdef bint JNTAJISIncrementalEncoderContext_put_shift(
    JNTAJISIncrementalEncoderContext* ctx,
    int next_shift_state
) nogil:
    if next_shift_state != ctx.e.shift_state:
        ctx.e.shift_state = next_shift_state
        ctx.p = <char *>PyBytesWriter_GrowAndUpdatePointer(ctx.writer, 1, ctx.p)
        if not ctx.p:
            ctx.err = JNTAJISError_MemoryError
            return False
        if next_shift_state == 0:
            ctx.p[0] = 0x0e
            ctx.p += 1
        elif next_shift_state == 1:
            ctx.p[0] = 0x0f
            ctx.p += 1
        else:
            ctx.err = JNTAJISError_AssertionError
            return False
    return True


cdef bint jis_put_siso(
    JNTAJISIncrementalEncoderContext* ctx,
    uint16_t jis
) nogil:
    if not JNTAJISIncrementalEncoderContext_put_shift(ctx, jis // (94 * 94)):
        return False
    ctx.p = <char *>PyBytesWriter_GrowAndUpdatePointer(ctx.writer, 2, ctx.p)
    if not ctx.p:
        ctx.err = JNTAJISError_MemoryError
        return False
    ctx.p[0] = 0x21 + jis // 94 % 94
    ctx.p[1] = 0x21 + jis % 94
    ctx.p += 2
    return True


cdef object JNTAJISIncrementalEncoderContext_flush_lookahead(
    JNTAJISIncrementalEncoderContext* ctx
):
    cdef jis_put_func put = ctx.e.put_jis
    cdef size_t i
    cdef uint32_t u
    cdef uint16_t jis
    cdef bint ok

    for i in range(ctx.e.lal):
        u = ctx.e.la[i]
        ok = lookup_rev_table(&jis, u)
        if ok:
            ok = put(ctx, jis)
        if not ok:
            if ctx.err == JNTAJISError_Success:
                JNTAJISIncrementalEncoderContext_put_replacement(ctx)
            else:
                JNTAJISIncrementalEncoderContext_raise(ctx)

    JNTAJISIncrementalEncoder_reset(ctx.e)


cdef object JNTAJISIncrementalEncoderContext_encode(
    JNTAJISIncrementalEncoderContext* ctx
):
    cdef jis_put_func put = ctx.e.put_jis
    cdef uint32_t u
    cdef uint16_t jis
    cdef JNTAJISIncrementalEncoder* e = ctx.e

    for ctx.pos in range(ctx.ul):
        u = PyUnicode_READ(ctx.uk, ctx.ud, ctx.pos)
        jis = sm_uni_to_jis_mapping(&e.state, u)
        if e.state == -1:
            if not put(ctx, jis):
                if ctx.err == JNTAJISError_Success:
                    JNTAJISIncrementalEncoderContext_put_replacement(ctx)
                else:
                    JNTAJISIncrementalEncoderContext_raise(ctx)
            e.lal = 0
            e.state = 0
        else:
            if e.lal >= sizeof(e.la) // sizeof(e.la[0]):
                raise JNTAJISIncrementalEncoderContext_createUnicodeEncodeError(
                    ctx, "lookahead buffer overflow"
                )
            e.la[e.lal] = u
            e.lal += 1
            if e.state == 0:
                JNTAJISIncrementalEncoderContext_flush_lookahead(ctx)


cdef void JNTAJISIncrementalEncoder_reset(JNTAJISIncrementalEncoder* e) noexcept:
    e.state = 0
    e.lal = 0


cdef object JNTAJISIncrementalEncoder_encode(
    JNTAJISIncrementalEncoder* e,
    unicode u,
    bint flush,
):
    cdef JNTAJISIncrementalEncoderContext ctx
    ctx.e = e
    ctx.u = <PyObject*>u  # borrow
    ctx.uk = PyUnicode_KIND(u)
    ctx.ud = PyUnicode_DATA(u)
    ctx.ul = PyUnicode_GET_LENGTH(u)
    ctx.pos = 0
    ctx.err = JNTAJISError_Success
    ctx.writer = PyBytesWriter_Create(ctx.ul * 2)
    if not ctx.writer:
        raise MemoryError()
    ctx.p = <char *>PyBytesWriter_GetData(ctx.writer)
    try:
        JNTAJISIncrementalEncoderContext_encode(&ctx)
        if flush:
            JNTAJISIncrementalEncoderContext_flush_lookahead(&ctx)
            JNTAJISIncrementalEncoderContext_put_shift(&ctx, 0)
        return PyBytesWriter_FinishWithPointer(ctx.writer, ctx.p)
    except:
        PyBytesWriter_Discard(ctx.writer)
        raise


ctypedef enum ConversionMode:
    ConversionMode_SISO              = 0
    ConversionMode_MEN1              = 1
    ConversionMode_JISX0208          = 2
    ConversionMode_JISX0208_TRANSLIT = 3


cdef jis_put_func jis_put_func_for_conversion_mode(int conv_mode):
    if conv_mode == ConversionMode_SISO:
        return jis_put_siso
    elif conv_mode == ConversionMode_MEN1:
        return jis_put_men_1
    elif conv_mode == ConversionMode_JISX0208:
        return jis_put_jisx0208
    elif conv_mode == ConversionMode_JISX0208_TRANSLIT:
        return jis_put_jisx0208_translit
    else:
        return NULL


cdef void JNTAJISIncrementalEncoder_fini(JNTAJISIncrementalEncoder* e):
    if e.encoding:
        Py_DECREF(<object>e.encoding)
        e.encoding = NULL


cdef object JNTAJISIncrementalEncoder_init(JNTAJISIncrementalEncoder* e, unicode encoding, int conv_mode):
    if len(encoding) == 0:
        raise ValueError("encoding cannot be empty")
    Py_INCREF(encoding)
    e.encoding = <PyObject*>encoding
    e.replacement = <uint16_t>-1
    e.put_jis = jis_put_func_for_conversion_mode(<int>conv_mode)
    if not e.put_jis:
        raise ValueError(f"unknown conversion mode: {conv_mode}")
    e.lal = 0
    e.shift_state = 0
    e.state = 0


cdef class IncrementalEncoder:
    """
    An IncrementalEncoder implementation.

    For the description of each method, please see the Python's
    codec documentation: https://docs.python.org/3/library/codecs.html#codecs.IncrementalEncoder
    """
    cdef JNTAJISIncrementalEncoder _impl

    # _impl is mutated in place (e.g. the lookahead buffer), so every access
    # is serialized per instance; this is required on free-threaded builds.

    def encode(self, in_, final):
        with cython.critical_section(self):
            return JNTAJISIncrementalEncoder_encode(&self._impl, in_, final)

    def reset(self):
        with cython.critical_section(self):
            JNTAJISIncrementalEncoder_reset(&self._impl)

    def getstate(self):
        with cython.critical_section(self):
            return self._impl.state * 2 + self._impl.shift_state

    def setstate(self, state):
        with cython.critical_section(self):
            self._impl.shift_state = state % 2
            self._impl.state = state // 2

    def __dealloc__(self):
        JNTAJISIncrementalEncoder_fini(&self._impl)

    def __init__(self, unicode encoding, int conv_mode):
        with cython.critical_section(self):
            JNTAJISIncrementalEncoder_fini(&self._impl)
            JNTAJISIncrementalEncoder_init(&self._impl, encoding, conv_mode)


def jnta_encode(unicode encoding, unicode in_, int conv_mode):
    """
    Encode a given Unicode string into JIS X 0208:1997 / JIS X 0213:2012.
    """

    cdef JNTAJISIncrementalEncoder e
    JNTAJISIncrementalEncoder_init(&e, encoding, conv_mode)
    try:
        return JNTAJISIncrementalEncoder_encode(&e, in_, True)
    finally:
        JNTAJISIncrementalEncoder_fini(&e)


ctypedef struct JNTAJISDecoder:
    PyObject* encoding
    PyObject* replacement  # NULL to raise on reserved codes
    int conv_mode
    int shift_offset
    int upper


cdef object JNTAJISDecoder_createUnicodeDecodeError(
    JNTAJISDecoder *d,
    object underlying,
    Py_ssize_t start,
    Py_ssize_t end,
    char *reason
):
    return UnicodeDecodeError(
        <object>d.encoding,
        underlying,
        start,
        end,
        (<bytes>reason).decode("ascii"),
    )


cdef object JNTAJISDecoder_decode(
    JNTAJISDecoder *d,
    object underlying,
    void* in_bytes,
    Py_ssize_t in_sz
):
    cdef unsigned char* in_ = <unsigned char *>in_bytes
    cdef unsigned char* p = in_
    cdef unsigned char* e = in_ + in_sz
    cdef unsigned int c0, c1
    cdef uint16_t jis
    cdef const ShrinkingTransliterationMapping* m
    cdef PyUnicodeWriter* writer
    cdef char[256] reason
    cdef size_t i

    writer = PyUnicodeWriter_Create(in_sz // 2)
    try:
        while p < e:
            if d.upper > 0:
                c0 = d.upper
                d.upper = 0
            else:
                c0 = p[0]
                p += 1

            if c0 >= 0x21 and c0 <= 0x7e:
                if p >= e:
                    d.upper = c0
                    break
                c1 = p[0]
                p += 1
                if c1 >= 0x21 and c1 <= 0x7e:
                    jis = d.shift_offset + (c0 - 0x21)  *94 + (c1 - 0x21)
                    m = &tx_mappings[jis]
                    if m.class_ == JISCharacterClass_RESERVED and d.replacement:
                        PyUnicodeWriter_WriteStr(writer, <object>d.replacement)
                    elif m.class_ == JISCharacterClass_RESERVED:
                        snprintf(
                            reason, sizeof(reason),
                            "JIS character %d-%d-%d does not have a corresponding unicode codepoint",
                            <int>(d.shift_offset // 94 // 94 + 1),
                            c0 - 0x20,
                            c1 - 0x20,
                        )
                        raise JNTAJISDecoder_createUnicodeDecodeError(
                            d,
                            underlying,
                            p - in_ - 2,
                            p - in_,
                            reason,
                        )
                    elif (
                        d.conv_mode == ConversionMode_JISX0208
                        and m.class_ != JISCharacterClass_KANJI_LEVEL_1
                        and m.class_ != JISCharacterClass_KANJI_LEVEL_2
                        and m.class_ != JISCharacterClass_JISX0208_NON_KANJI
                    ):
                        snprintf(
                            reason, sizeof(reason),
                            "JIS character %d-%d-%d is not part of JIS X 0208",
                            <int>(d.shift_offset // 94 // 94 + 1),
                            c0 - 0x20,
                            c1 - 0x20,
                        )
                        raise JNTAJISDecoder_createUnicodeDecodeError(
                            d,
                            underlying,
                            p - in_ - 2,
                            p - in_,
                            reason,
                        )
                    elif (
                        d.conv_mode == ConversionMode_JISX0208_TRANSLIT
                        and (
                            m.class_ == JISCharacterClass_JISX0213_NON_KANJI
                            or m.class_ == JISCharacterClass_KANJI_LEVEL_3
                            or m.class_ == JISCharacterClass_KANJI_LEVEL_4
                        )
                        and m.tx_len > 0
                    ):
                        for i in range(m.tx_len):
                            PyUnicodeWriter_WriteChar(writer, <Py_UCS4>m.tx_us[i])
                    else:
                        PyUnicodeWriter_WriteChar(writer, <Py_UCS4>m.us[0])
                        if m.us[1] != <uint32_t>-1:
                            PyUnicodeWriter_WriteChar(writer, <Py_UCS4>m.us[1])
                else:
                    # Only the first byte is malformed; c1 may start a valid sequence.
                    snprintf(
                        reason, sizeof(reason),
                        "unexpected byte \\x%02x after \\x%02x",
                        c1, c0,
                    )
                    raise JNTAJISDecoder_createUnicodeDecodeError(
                        d,
                        underlying,
                        p - in_ - 2,
                        p - in_ - 1,
                        reason,
                    )
            else:
                # Plane selection bytes are only valid in ConversionMode.SISO.
                if c0 == 0x0e and d.conv_mode == ConversionMode_SISO:
                    d.shift_offset = 0
                elif c0 == 0x0f and d.conv_mode == ConversionMode_SISO:
                    d.shift_offset = 94 * 94
                else:
                    snprintf(
                        reason, sizeof(reason),
                        "unexpected byte \\x%02x",
                        c0,
                    )
                    raise JNTAJISDecoder_createUnicodeDecodeError(
                        d,
                        underlying,
                        p - in_ - 1,
                        p - in_,
                        reason,
                    )
    except:
        PyUnicodeWriter_Discard(writer)
        raise
    return PyUnicodeWriter_Finish(writer)


cdef void JNTAJISDecoder_fini(JNTAJISDecoder *d):
    Py_DECREF(<object>d.encoding)
    if d.replacement:
        Py_DECREF(<object>d.replacement)


cdef object JNTAJISDecoder_init(
    JNTAJISDecoder *d,
    unicode encoding,
    int conv_mode,
    unicode replacement,
):
    if len(encoding) == 0:
        raise ValueError("encoding cannot be empty")
    if jis_put_func_for_conversion_mode(conv_mode) == NULL:
        raise ValueError(f"unknown conversion mode: {conv_mode}")
    Py_INCREF(encoding)
    d.encoding = <PyObject*>encoding
    if replacement is None:
        d.replacement = NULL
    else:
        Py_INCREF(replacement)
        d.replacement = <PyObject*>replacement
    d.conv_mode = conv_mode
    d.shift_offset = 0
    d.upper = 0


def jnta_decode(
    unicode encoding,
    bytes in_,
    int conv_mode=ConversionMode_SISO,
    unicode replacement=None,
):
    """
    Decode a given JIS character sequence into a Unicode string.
    """

    cdef JNTAJISDecoder d
    JNTAJISDecoder_init(&d, encoding, conv_mode, replacement)
    try:
        retval = JNTAJISDecoder_decode(&d, in_, <char *>in_, len(in_))
        if d.upper > 0:
            raise JNTAJISDecoder_createUnicodeDecodeError(
                &d, in_, len(in_) - 1, len(in_),
                "incomplete multibyte character",
            )
        return retval
    finally:
        JNTAJISDecoder_fini(&d)


class TransliterationError(Exception):
    pass


ctypedef struct JNTAJISShrinkingTransliteratorContext:
    PyUnicodeWriter* writer
    PyObject *replacement
    bint passthrough
    PyObject *in_
    int uk
    void* ud
    Py_ssize_t ul
    Py_ssize_t pos
    int state
    uint32_t[32] la
    size_t lal
    bint finished


cdef object JNTAJISShrinkingTransliteratorContext_put_replacement(
    JNTAJISShrinkingTransliteratorContext* t,
    Py_UCS4 u,
):
    if t.passthrough:
        PyUnicodeWriter_WriteChar(t.writer, u)
    else:
        if len(<object>t.replacement) == 0:
            raise TransliterationError(f"transliteration failed at position {t.pos}")
        PyUnicodeWriter_WriteStr(t.writer, <object>t.replacement)


cdef object JNTAJISIncrementalEncoderContext_put(
    JNTAJISShrinkingTransliteratorContext* t,
    uint16_t jis
):
    cdef const ShrinkingTransliterationMapping* m = &tx_mappings[jis]
    cdef size_t i

    if m.class_ == JISCharacterClass_RESERVED:
        return False
    else:
        if (
            (
                m.class_ == JISCharacterClass_JISX0213_NON_KANJI or
                m.class_ == JISCharacterClass_KANJI_LEVEL_3 or
                m.class_ == JISCharacterClass_KANJI_LEVEL_4
            )
            and m.tx_len > 0
        ):
            for i in range(m.tx_len):
                PyUnicodeWriter_WriteChar(t.writer, <Py_UCS4>m.tx_us[i])
        else:
            PyUnicodeWriter_WriteChar(t.writer, <Py_UCS4>m.us[0])
            if m.us[1] != <uint32_t>-1:
                PyUnicodeWriter_WriteChar(t.writer, <Py_UCS4>m.us[1])
        return True


cdef object JNTAJISShrinkingTransliteratorContext_do(
    JNTAJISShrinkingTransliteratorContext* t,
):
    cdef Py_UCS4 u
    cdef uint16_t jis
    cdef size_t i
    cdef const ShrinkingTransliterationMapping* m

    for t.pos in range(t.ul):
        u = PyUnicode_READ(t.uk, t.ud, t.pos)
        jis = sm_uni_to_jis_mapping(&t.state, u)
        if t.state == -1:
            if not JNTAJISIncrementalEncoderContext_put(t, jis):
                JNTAJISShrinkingTransliteratorContext_put_replacement(t, u)
            t.state = 0
        else:
            t.la[t.lal] = u
            t.lal += 1
            if t.state == 0:
                for i in range(t.lal):
                    if not lookup_rev_table(&jis, t.la[i]):
                        JNTAJISShrinkingTransliteratorContext_put_replacement(t, u)
                        continue
                    else:
                        if not JNTAJISIncrementalEncoderContext_put(t, jis):
                            JNTAJISShrinkingTransliteratorContext_put_replacement(t, u)
                t.lal = 0

    return True

cdef unicode JNTAJISShrinkingTransliteratorContext_get_result(
    JNTAJISShrinkingTransliteratorContext* t,
):
    t.finished = 1
    return PyUnicodeWriter_Finish(t.writer)


cdef void JNTAJISShrinkingTransliteratorContext_fini(
    JNTAJISShrinkingTransliteratorContext* t,
):
    if not t.finished:
        PyUnicodeWriter_Discard(t.writer)
    Py_DECREF(<object>t.in_)
    Py_DECREF(<object>t.replacement)


cdef JNTAJISShrinkingTransliteratorContext_init(
    JNTAJISShrinkingTransliteratorContext* t,
    unicode in_,
    unicode replacement,
    bint passthrough,
):
    # Create the writer first so that a failure leaves nothing to release.
    t.writer = PyUnicodeWriter_Create(len(in_))
    Py_INCREF(in_)
    t.in_ = <PyObject*>in_
    Py_INCREF(replacement)
    t.replacement = <PyObject*>replacement
    t.uk = PyUnicode_KIND(in_)
    t.ud = PyUnicode_DATA(in_)
    t.ul = PyUnicode_GET_LENGTH(in_)
    t.state = 0
    t.lal = 0
    t.finished = 0
    t.passthrough = passthrough


def jnta_shrink_translit(unicode in_, unicode replacement=u"\ufffd", bint passthrough=False):
    """
    Transliterate a Unicode string according to the NTA shrink mappings.
    """

    cdef JNTAJISShrinkingTransliteratorContext ctx

    JNTAJISShrinkingTransliteratorContext_init(&ctx, in_, replacement, passthrough)
    try:
        JNTAJISShrinkingTransliteratorContext_do(&ctx)
        return JNTAJISShrinkingTransliteratorContext_get_result(&ctx)
    finally:
        JNTAJISShrinkingTransliteratorContext_fini(&ctx)


cdef bint MJShrinkMappingUnicodeSet_valid(const MJShrinkMappingUnicodeSet *sm) nogil:
    cdef size_t i
    for i in range(sizeof(sm._0) // sizeof(sm._0[0])):
        if sm._0[i] != <uint32_t>-1:
            return 1
    for i in range(sizeof(sm._1) // sizeof(sm._1[0])):
        if sm._1[i] != <uint32_t>-1:
            return 1
    for i in range(sizeof(sm._2) // sizeof(sm._2[0])):
        if sm._2[i] != <uint32_t>-1:
            return 1
    for i in range(sizeof(sm._3) // sizeof(sm._3[0])):
        if sm._3[i] != <uint32_t>-1:
            return 1
    return 0


cdef bint lookup_mj_mapping_table(const MJMappingSet** pms, uint32_t u) nogil:
    cdef size_t l = sizeof(urange_to_mj_mappings) // sizeof(urange_to_mj_mappings[0])
    cdef size_t s = 0, e = l
    cdef size_t m, i
    cdef const URangeToMJMappings* um
    cdef const MJMappingSet* ms
    while s < e and e <= l:
        m = (s + e) // 2
        um = &urange_to_mj_mappings[m]
        if u < um.start:
            e = m
            continue
        elif u > um.end:
            s = m + 1
            continue
        if u > um.end:
            break
        ms = &um.mss[u - um.start]
        if ms.l == 0:
            break
        pms[0] = ms
        return True
    return False


ctypedef struct MJShrinkCandidates:
    size_t l
    UIVSPair[20]* a
    size_t* al
    size_t* is_


cdef Py_UCS4 to_ivs(int n) nogil:
    if n < 16:
        return 0xfe00 + n
    else:
        return 0xe00f0 + n


cdef object MJShrinkCandidates_append_candidates(MJShrinkCandidates* cands, list li, int limit):
    cdef size_t i
    cdef Py_ssize_t l
    cdef PyUnicodeWriter* w
    cdef UIVSPair* c

    while True:
        if limit >= 0:
            limit -= 1
            if limit < 0:
                break
        l = 0
        for i in range(cands.l):
            l += 2 if cands.a[i][cands.is_[i]].sv else 1

        w = PyUnicodeWriter_Create(l)
        try:
            for i in range(cands.l):
                c = &cands.a[i][cands.is_[i]]
                PyUnicodeWriter_WriteChar(w, c.u)
                if c.sv:
                    PyUnicodeWriter_WriteChar(w, to_ivs(c.s))
        except:
            PyUnicodeWriter_Discard(w)
            raise

        li.append(PyUnicodeWriter_Finish(w))

        for i in range(cands.l):
            cands.is_[i] += 1
            if cands.is_[i] < cands.al[i]:
                break
            cands.is_[i] = 0
        else:
            break


cdef void MJShrinkCandidates_fini(MJShrinkCandidates* cands) noexcept:
    if cands.a != NULL:
        free(cands.a)
    if cands.al != NULL:
        free(cands.al)
    if cands.is_ != NULL:
        free(cands.is_)


cdef int resolve_ivs_no(Py_UCS4 n) nogil:
    # VS1 to VS16
    if n >= 0xfe00 and n < 0xfe10:
        return <int>n - <int>0xfe00
    # VS17 to VS256
    if n >= 0xe0100 and n < 0xe01f0:
        return <int>n - <int>0xe00f0
    return -1


cdef MJShrinkCandidates_init(MJShrinkCandidates* cands, unicode in_, int combo):
    cdef int uk = PyUnicode_KIND(in_)
    cdef Py_ssize_t ul = PyUnicode_GET_LENGTH(in_)
    cdef void* ud = PyUnicode_DATA(in_)
    cdef Py_ssize_t i = 0
    cdef size_t k, j, l, p
    cdef int iv
    cdef Py_UCS4 u, nu
    cdef uint32_t uu
    cdef const MJShrinkMappingUnicodeSet* sm
    cdef const MJMappingSet* ms
    cdef const MJMapping* cmm[64]
    cdef const MJMapping* mm
    cdef const MJMapping** cmmp
    cdef const MJMapping** cmme
    cdef UIVSPair[20] c 
    cdef UIVSPair[20]* a
    cdef size_t* al
    cdef size_t* is_

    a = <UIVSPair[20]*>calloc(ul, sizeof(UIVSPair[20]))
    if a == NULL:
        raise MemoryError()
    al = <size_t*>calloc(ul, sizeof(size_t))
    if al == NULL:
        free(a)
        raise MemoryError()
    is_ = <size_t*>calloc(ul, sizeof(size_t))
    if is_ == NULL:
        free(al)
        free(a)
        raise MemoryError()

    p = 0
    while i < ul:
        is_[p] = 0
        l = 0
        iv = -1
        u = PyUnicode_READ(uk, ud, i)
        i += 1
        if i < ul:
            nu = PyUnicode_READ(uk, ud, i)
            iv = resolve_ivs_no(nu)
            if iv >= 0:
                i += 1

        cmme = cmm
        if lookup_mj_mapping_table(&ms, u):
            if iv >= 0:
                # expecting exact match
                for j in range(ms.l):
                    mm = &ms.ms[j]
                    for k in range(sizeof(mm.v) / sizeof(mm.v[0])):
                        if not mm.v[k].v:
                            mm = NULL
                            break
                        if mm.v[k].u == u and mm.v[k].sv and mm.v[k].s == iv:
                            break
                    else:
                        mm = NULL
                    if mm != NULL:
                        cmmp = cmm
                        while cmmp < cmme:
                            if cmmp[0] == mm:
                                break
                            cmmp += 1
                        else:
                            cmme[0] = mm
                            cmme += 1
                            if cmme >= cmm + sizeof(cmm) / sizeof(cmm[0]):
                                raise MemoryError()
                        break
            else:
                # search for all candidates
                for j in range(ms.l):
                    mm = &ms.ms[j]
                    for k in range(sizeof(mm.v) / sizeof(mm.v[0])):
                        if not mm.v[k].v:
                            mm = NULL
                            break
                        if mm.v[k].u == u and not mm.v[k].sv:
                            break
                    else:
                        mm = NULL
                    if mm != NULL:
                        cmmp = cmm
                        while cmmp < cmme:
                            if cmmp[0] == mm:
                                break
                            cmmp += 1
                        else:
                            cmme[0] = mm
                            cmme += 1
                            if cmme >= cmm + sizeof(cmm) / sizeof(cmm[0]):
                                raise MemoryError()
                if combo & 16 == 0:
                    # narrow down to the canonical glyph, if any
                    cmmp = cmm
                    while cmmp < cmme:
                        if cmmp[0].iu == u:
                            cmm[0] = cmmp[0]
                            cmme = cmm + 1
                            break
                        cmmp += 1

        cmmp = cmm
        while cmmp < cmme:
            mm = cmmp[0]

            sm = &mj_shrink_mappings[mm.mj]
            if MJShrinkMappingUnicodeSet_valid(sm):
                if combo & 1 != 0:
                    for j in range(sizeof(sm._0) // sizeof(sm._0[0])):
                        uu = sm._0[j]
                        if uu == <uint32_t>-1:
                            break
                        if uu == u and iv < 0:
                            continue
                        for k in range(l):
                            if c[k].u == uu and not c[k].sv:
                                break
                        else:
                            c[l].u = uu
                            c[l].v = True
                            c[l].sv = False
                            c[l].s = 0
                            l += 1
                if combo & 2 != 0:
                    for j in range(sizeof(sm._1) // sizeof(sm._1[0])):
                        uu = sm._1[j]
                        if uu == <uint32_t>-1:
                            break
                        if uu == u and iv < 0:
                            continue
                        for k in range(l):
                            if c[k].u == uu and not c[k].sv:
                                break
                        else:
                            c[l].u = uu
                            c[l].v = True
                            c[l].sv = False
                            c[l].s = 0
                            l += 1
                if combo & 4 != 0:
                    for j in range(sizeof(sm._2) // sizeof(sm._2[0])):
                        uu = sm._2[j]
                        if uu == <uint32_t>-1:
                            break
                        if uu == u and iv < 0:
                            continue
                        for k in range(l):
                            if c[k].u == uu and not c[k].sv:
                                break
                        else:
                            c[l].u = uu
                            c[l].v = True
                            c[l].sv = False
                            c[l].s = 0
                            l += 1
                if combo & 8 != 0:
                    for j in range(sizeof(sm._3) // sizeof(sm._3[0])):
                        uu = sm._3[j]
                        if uu == <uint32_t>-1:
                            break
                        if uu == u and iv < 0:
                            continue
                        for k in range(l):
                            if c[k].u == uu and not c[k].sv:
                                break
                        else:
                            c[l].u = uu
                            c[l].v = True
                            c[l].sv = False
                            c[l].s = 0
                            l += 1
            cmmp += 1

        cmmp = cmm
        while cmmp < cmme:
            mm = cmmp[0]

            for j in range(sizeof(mm.v) / sizeof(mm.v[0])):
                if not mm.v[j].v:
                    break
                if not mm.v[j].sv:
                    uu = mm.v[j].u
                    for k in range(l):
                        if c[k].u == uu and not c[k].sv:
                            break
                    else:
                        c[l].u = uu
                        c[l].v = True
                        c[l].sv = False
                        c[l].s = 0
                        l += 1

            cmmp += 1

        if l == 0:
            c[0].u = u
            c[0].v = True
            c[0].sv = iv >= 0
            c[0].s = iv
            l = 1
        al[p] = l
        memcpy(a[p], c, sizeof(UIVSPair[20]))
        p += 1

    cands.l = p
    cands.a = a
    cands.al = al
    cands.is_ = is_


def mj_shrink_candidates(unicode in_, int combo, int limit = 100):
    cdef MJShrinkCandidates cands
    cands.a = cands.al = cands.is_ = NULL
    retval = []
    try:
        MJShrinkCandidates_init(&cands, in_, combo)
        MJShrinkCandidates_append_candidates(&cands, retval, limit)
    finally:
        MJShrinkCandidates_fini(&cands)
    return retval
