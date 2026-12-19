# German base-form list

`de.tsv.xz` is the word list ciyue-web downloads, on request, to look up German base forms on the device (see `docs-web/lemma.md`). It is not part of the app package.

- Built with `tools/build_lemma_table.py` from simplemma 2.0.0 (https://github.com/adbar/simplemma), German dictionary.
- Format: xz-compressed UTF-8, one `form<TAB>lemma` per line, sorted by bytes. An empty lemma means the form is its own base form.
- The app checks the file against the SHA-256 in `lib/services/lemma_table.dart`; rebuilding it means updating that value.

## Credits and licenses

simplemma is MIT-licensed (`licenses/simplemma-MIT.txt`). Its word lists come from these sources, under their own licenses (texts in `licenses/`, copied from simplemma):

- Lemmatization lists by Michal Měchura (Open Database License)
- Wiktionary entries packaged by the Kaikki project (CC BY-SA)
- FreeLing project (see `licenses/Other.txt`)
- spaCy lookups data, Unimorph project
- Wikinflection corpus by Eleni Metheniti (CC BY 4.0)
- Universal Dependencies treebanks for corrections (CC BY / CC BY-SA, see `licenses/UD_Treebanks.txt`)

This list is a derived database and is shared under the same terms.
