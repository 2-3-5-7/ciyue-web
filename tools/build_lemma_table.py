#!/usr/bin/env python3
"""Builds data/lemma/de.tsv.xz, the German word list for base forms.

ciyue-web looks up base forms on the device with this list (see
docs-web/lemma.md). It is simplemma's German dictionary
(https://github.com/adbar/simplemma, MIT; data sources and licenses in
data/lemma/README.md), one "form<TAB>lemma" line per word form, sorted by
UTF-8 bytes so the app can binary-search the file without loading it.

A line with an empty lemma means "this form is its own base form"; it is
kept only where looking the form up with the other capitalisation would
find a different word (Haus -> Haus, while haus -> hausen).

Usage: python3 -m pip install simplemma==2.0.0
       python3 -I tools/build_lemma_table.py data/lemma/de.tsv.xz
"""

import hashlib
import lzma
import sys

from simplemma.strategies.dictionaries.dictionary_factory import (
    DefaultDictionaryFactory,
)

MAX_LINE_BYTES = 400  # the app reads 512-byte windows


def other_case(token: str) -> str:
    """The second key simplemma's dictionary lookup tries."""
    return token.lower() if token[:1].isupper() else token.capitalize()


def main(output: str) -> None:
    dictionary = DefaultDictionaryFactory().get_dictionary("de")
    lines = []
    for form in dictionary:
        lemma = dictionary[form]
        if "\t" in form or "\n" in form or "\t" in lemma or "\n" in lemma:
            continue
        if lemma != form:
            lines.append(f"{form}\t{lemma}".encode())
        elif dictionary.get(other_case(form)) is not None:
            lines.append(f"{form}\t".encode())
    lines.sort()
    for line in lines:
        assert len(line) <= MAX_LINE_BYTES, line
    body = b"\n".join(lines) + b"\n"
    filters = [{"id": lzma.FILTER_LZMA2, "preset": 9, "dict_size": 1 << 22}]
    with lzma.open(
        output, "wb", format=lzma.FORMAT_XZ, check=lzma.CHECK_CRC32,
        filters=filters,
    ) as handle:
        handle.write(body)
    with open(output, "rb") as handle:
        digest = hashlib.sha256(handle.read()).hexdigest()
    print(f"{len(lines)} lines, {len(body)} bytes unpacked")
    print(f"sha256 {digest}")


if __name__ == "__main__":
    main(sys.argv[1])
