// ciyue-web: the dictionaries Zack shared on pnl.dev (Dictionariez Trove,
// user 2-3-5-7), built in so they can be added in one step, with three
// presets that use them.
//
// Source posts, read on 2026-12-18/19 through pnl.dev's public post API.
// Only each dictionary's own address is built in: the [Lemma] editions,
// which go through Zack's lemma redirect service, are left out, because
// lemmatization is meant to become one app-wide setting. AI
// chat pages are filled with the prompt but never sent until the user
// presses the button (autoSend is off).

import "package:ciyue/database/app/daos.dart";
import "package:ciyue/repositories/dictionary_presets.dart";
import "package:ciyue/repositories/web_dictionary.dart";

/// The built-in list, in the Dictionariez format.
const pnlDefaultDictionariesJson = r"""
[
  {
    "dictName": "PONS (DE-EN)",
    "windowUrl": "https://en.pons.com/translate/german-english/<word>",
    "css": "body > *:not(:has(#dictionary)), body *:has(> main) > *:not(main), main > *:not(:has(#dictionary)), main *:has(> #TranslationLayout) > *:not(#TranslationLayout), #TranslationLayout *:has(> #translation-results) > *:not(#translation-results), #translation-results > *:not(:has(#dictionary)) { display: none !important; } [data-e2e=\"other-dictionaries\"], [data-slot=\"mpu\"], div:has(> [data-e2e=\"see-more-conjugations\"]), [data-e2e=\"translation-target\"] + div { display: none !important; } div:has(> div > [data-e2e=\"see-more-conjugations\"]) { max-height: none !important; } .container { max-width: none !important; } main, .main { display: block !important; } body, main, body *:has(> main), main *:has(> #TranslationLayout), #TranslationLayout, #TranslationLayout *:has(> #translation-results), #translation-results > *:has(#dictionary) { padding: 0 !important; margin: 0 !important; background: #fff !important; } #translation-results { padding: 50px 0 0 0 !important; margin: 0 !important; background: #fff !important; } .gap-4 { gap: 0 !important; } .py-4 { padding-block: 0 !important; }"
  },
  {
    "dictName": "Cambridge (DE-EN)",
    "windowUrl": "https://dictionary.cambridge.org/dictionary/german-english/<word>",
    "css": "header, footer, nav, aside, amp-sidebar, .topNavBar, #searchBar, .hfr-s, .hdn.hdb-m.hfl-m, .ctop, [id^=\"ad_\"], .wordlist-add-button, .entry-body > h1, *:has(~ .normal-entry):not(.cid), .definition-src, .degs > *:last-child, .dsource, div:has(> #stickyslot_placeholder), .entry-body + div { display: none !important; } article#page-content { float: none !important; width: 100% !important; max-width: 800px !important; margin: 0 auto !important; padding: 20px !important; } .exemple-desktop table { margin-bottom: 0 !important; } .cc { padding-top: 35px !important; } .x { padding: 0 !important; } .lbb.lb-cm { padding-bottom: 10px !important; } @media screen and (max-width: 768px) { .exemple-desktop { display: none !important; } .exemple-mobile { display: block !important; } } @media screen and (min-width: 769px) { .exemple-mobile { display: none !important; } }"
  },
  {
    "dictName": "Langenscheidt (DE-EN)",
    "windowUrl": "https://en.langenscheidt.com/german-english/<word>",
    "css": "html{scroll-padding-top:60px!important}#inner-content>*:not(article):not(section),.headline,.subline,.source-section,.source-info,.synonym-entry~.reference,.more.example.external-example .source-notice,.text-to-speech,header#header,footer#footer,#left_col,#right_col,#rating,#feedback,#newsletter,#totop,.afs_ads,[id^=\"ad_\"],#onetrust-consent-sdk,#onetrust-banner-sdk{display:none!important}body{padding:60px 15px 20px!important}#main-grid,#content,#inner-content{width:100%!important;max-width:800px!important;margin:0 auto!important;padding:0!important;box-sizing:border-box!important;float:none!important}@media screen and (max-width:640px){.additional-entry .col2{display:block!important;width:100%!important;margin-top:6px!important}}"
  },
  {
    "dictName": "Collins (DE-EN)",
    "windowUrl": "https://www.collinsdictionary.com/dictionary/german-english/<word>",
    "css": "main { padding-top: 35px !important; } body > *:not(main), main > *:not(#main_content), #main_content > *:not(.res_cell_center), .res_cell_center > *:not(.dc), .dc > *:not(article), article > *:not(.he):not(.cB-n-w), .he > *:not(.page), .share-button, #share-modal, #popup-modal, .pronIPASymbol, .verbtable, .copyright, [data-type-block=\"definition.title.type.examples\"] > .cB-h, [data-type-block=\"definition.title.type.examples\"] > .ex-info, .type-example .credits, .cB.cB-n-w .h2_entry, .cB.cB-n-w *:has(> .extra-link) { display: none !important; } .content.definitions.dictionary { margin-bottom: 0 !important; } [data-type-block=\"definition.title.type.examples\"] > .titleExType { margin-top: 0 !important; } .res_cell_center { width: 100% !important; max-width: none !important; } .res_cell_center_content { padding: 0 !important; } .dc .cB.cB-n-w .entry_title { margin: 0 !important; } .columns-block { break-inside: avoid !important; } @media screen and (min-width: 640px) { .cB.cB-n-w .columns2 { column-count: 2 !important; } }"
  },
  {
    "dictName": "Eudic German (zh-CN)",
    "windowUrl": "https://www.godic.net/dicts/de/<word>",
    "css": "body > *:not(#body) { display: none !important; }\n#body > *:not(#bodycontent) { display: none !important; }\n#bodycontent > *:not(#dict-body) { display: none !important; }\n#bodycontent { padding-left: 0 !important; padding-right: 0 !important; min-width: 0 !important; }\n#dict-body { padding: 35px 12px 12px 12px !important; box-sizing: border-box !important; min-width: 0 !important; }\n#exp-head { width: auto !important; }\n.ui-tabs-nav { width: auto !important; height: auto !important; display: flex !important; flex-wrap: wrap !important; }\n#customize-tabs, #masker, .wordsRating, #noteRelate, #addNote { display: none !important; }\n#cg_table table th, #cg_table table td { min-width: 0 !important; }\nhtml, body { overflow-x: hidden !important; max-width: 100vw !important; }\nins.adsbygoogle, .google-auto-placed, [data-google-ad-efd], .google-aiuf, .goog-rentries, [data-google-container-id], [data-google-query-id], [id^=\"aswift_\"], iframe[name^=\"google_ads\"], #google_esf, .google-anno-skip, .goog-rentry { display: none !important; }\n.adsInfo, .adsInfo ~ p { display: none !important; }\n*:has(+ .adsInfo) { display: none !important; }\nhtml > ins.adsbygoogle, html > [id^=\"google-anno\"], html > [id^=\"google_\"], html > .google-auto-placed, html > [class*=\"adsbygoogle\"] { visibility: hidden !important; transform: scale(0) !important; clip-path: inset(100%) !important; width: 0 !important; height: 0 !important; max-width: 0 !important; max-height: 0 !important; pointer-events: none !important; }\n#google-anno-sa, #google-anno-sa-glow, .google-anno-sa-qtx, .google-anno-sa-intent-icon, #gda { display: none !important; }"
  },
  {
    "dictName": "DWDS (DE-DE)",
    "windowUrl": "https://www.dwds.de/wb/<word>",
    "css": "body > *:not(main), main > *:not(.container-fluid), .container-fluid > *:not(.row), .citation-help, .article-share-container, .dwdswb-featured, .whatis, .help-block, [data-content-piece=\"Etymologie\"] + p, .ext-separator, .rightcol > p:first-of-type, .rightcol > p:first-of-type ~ *, .dwds-article-icons-wrapper, .article-leftcol > div:first-of-type, [class^=\"ext-quelle\"], [class*=\" ext-quelle\"], .map-icons, .dwds-wp-beam, p:has(+ [data-content-piece=\"Verwendungsbeispiele\"]), [data-content-piece=\"Verwendungsbeispiele\"] + div, [data-content-piece=\"Wortprofil\"] + div + p { display: none !important; } main { padding: 0 !important; margin: 0 !important; } body { padding-top: 50px !important; padding-bottom: 50px !important; } .table { margin-bottom: 0 !important; } .rightcol { margin-top: 0 !important; } .dwdswb-ft-blocks-wrapper { padding-bottom: 0 !important; } .hom-entry-list { margin-bottom: 0 !important; }"
  },
  {
    "dictName": "Duden (DE-DE)",
    "windowUrl": "https://www.duden.de/rechtschreibung/<word>",
    "css": "body > *:not(.dialog-off-canvas-main-canvas), .dialog-off-canvas-main-canvas > *:not(.tabloid), .tabloid > *:not(.tabloid__sheet), .tabloid__sheet > *:not(main), main > *:not(.tabloid__main-column), .tabloid__main-column > *:not(article):not(article + div), .tile__wrapper, .division__info, .tuple__icon, .gizmo, nav.more, .mobile_tile_banner { display: none !important; } body, main, .tabloid { padding: 0 !important; margin: 0 !important; background: #fff !important; } .tabloid__sheet { padding: 0 !important; margin: 0 !important; background: #fff !important; grid-template-rows: none !important; } .tabloid__main-column { padding: 50px 20px 20px !important; margin: 0 !important; background: #fff !important; } .division { padding-top: 0 !important; padding-bottom: 0 !important; } .pronunciation-guide__diction-type { margin-bottom: 0 !important; } .pronunciation-guide__diction-type:nth-of-type(n+2) { margin-top: 0 !important; } .enumeration__item { padding-top: 10px !important; padding-bottom: 10px !important; padding-right: 0 !important; } .enumeration__sub-item { padding-bottom: 0 !important; padding-left: 10px !important; } .note { padding: 15px !important; }"
  },
  {
    "dictName": "Verbformen (Dict)",
    "windowUrl": "https://www.woerter.net/?w=<word>",
    "css": "body > *:not(article), article > *:not(:first-child), article > div:first-child > *:not(.rAbschnitt):not(.rInfo):not(.rNoSelect), article .rInfo > *:nth-child(1), article .rInfo > *:nth-child(2), article hr:last-of-type, article hr:last-of-type ~ * { display: none !important; }\narticle > div:first-child > .rNoSelect { display: inline-block !important; }\narticle .rAbschnitt, article .rInfo, article > div:first-child > .rNoSelect { float: none !important; }\narticle .rAbschnitt, article .rInfo { width: 100% !important; margin: 0 !important; }\narticle .rAbschnitt > div { margin: 0 !important; }\narticle > div:first-child { padding: 56px 12px 12px 12px !important; box-sizing: border-box !important; }"
  },
  {
    "dictName": "Verbformen (Forms)",
    "windowUrl": "https://www.verbformen.com/?w=<word>",
    "css": "body > *:not(article), article > *:not(:first-child), article > div:first-child > *:not(.rAbschnitt):not(.rInfo):not(.rNoSelect), div[id^=\"divZufaellig\"], .aAnz, #indikativ, #indikativ + section, #konjunktiv, #konjunktiv + section, #konditional, #konditional + section, #imperativ, #imperativ + section, #infinit, #infinit + section, #schwach, #schwach + section, #gemischt, #gemischt + section, #praedikativ, #praedikativ + section, article .rInfo > *, article hr:last-of-type:not(article .rInfo > nav:nth-of-type(2) hr), article hr:last-of-type:not(article .rInfo > nav:nth-of-type(2) hr) ~ * { display: none !important; }\n#Beispiele, #Beispiele + section, #Bedeutungen, #Bedeutungen + section, #Praepositionen, #Praepositionen + section, article .rInfo > nav:nth-of-type(2) { display: block !important; }\narticle > div:first-child > .rNoSelect { display: inline-block !important; }\narticle .rAbschnitt, article .rInfo, article > div:first-child > .rNoSelect { float: none !important; }\narticle .rAbschnitt, article .rInfo { width: 100% !important; margin: 0 !important; }\narticle .rAbschnitt > div { margin: 0 !important; }\narticle > div:first-child { padding: 56px 12px 12px 12px !important; box-sizing: border-box !important; }"
  },
  {
    "dictName": "Reverso (DE-EN)",
    "windowUrl": "https://dictionary.reverso.net/german-english/<word>",
    "css": "app-root > *:not(app-translation-page), app-translation-page > *:not(.translation-page__grid), .translation-page__grid > *:not(main), app-context-view-switch, .context-list__suggestions-container, .example-list__see-more-wrapper, .context-list__see-more-translations, .syn-ant-block__more, .translation-page__neighbor-wrapper, .translation-header__ads-container, app-ads-block { display: none !important; } main { padding-top: 35px !important; }",
    "noAdBlocker": true
  },
  {
    "dictName": "Cambridge (EN-DE)",
    "windowUrl": "https://dictionary.cambridge.org/dictionary/english-german/<word>",
    "css": "header, footer, nav, aside, amp-sidebar, .topNavBar, #searchBar, .hfr-s, .hdn.hdb-m.hfl-m, .ctop, [id^=\"ad_\"], .wordlist-add-button, .entry-body > h1, *:has(~ .normal-entry):not(.cid), .definition-src, .degs > *:last-child, .dsource, div:has(> #stickyslot_placeholder), .entry-body + div { display: none !important; } article#page-content { float: none !important; width: 100% !important; max-width: 800px !important; margin: 0 auto !important; padding: 20px !important; } .exemple-desktop table { margin-bottom: 0 !important; } .cc { padding-top: 35px !important; } .x { padding: 0 !important; } .lbb.lb-cm { padding-bottom: 10px !important; } @media screen and (max-width: 768px) { .exemple-desktop { display: none !important; } .exemple-mobile { display: block !important; } } @media screen and (min-width: 769px) { .exemple-mobile { display: none !important; } }",
    "ciyueNoLemma": true
  },
  {
    "dictName": "Langenscheidt (EN-DE)",
    "windowUrl": "https://en.langenscheidt.com/english-german/<word>",
    "css": "html{scroll-padding-top:60px!important}#inner-content>*:not(article):not(section),.headline,.subline,.source-section,.source-info,.synonym-entry~.reference,.more.example.external-example .source-notice,.text-to-speech,header#header,footer#footer,#left_col,#right_col,#rating,#feedback,#newsletter,#totop,.afs_ads,[id^=\"ad_\"],#onetrust-consent-sdk,#onetrust-banner-sdk{display:none!important}body{padding:60px 15px 20px!important}#main-grid,#content,#inner-content{width:100%!important;max-width:800px!important;margin:0 auto!important;padding:0!important;box-sizing:border-box!important;float:none!important}@media screen and (max-width:640px){.additional-entry .col2{display:block!important;width:100%!important;margin-top:6px!important}}",
    "ciyueNoLemma": true
  },
  {
    "dictName": "Collins (EN-DE)",
    "windowUrl": "https://www.collinsdictionary.com/dictionary/english-german/<word>",
    "css": "main { padding-top: 35px !important; } body > *:not(main), main > *:not(#main_content), #main_content > *:not(.res_cell_center), .res_cell_center > *:not(.dc), .dc > *:not(article), article > *:not(.he):not(.cB-n-w), .he > *:not(.page), .share-button, #share-modal, #popup-modal, .pronIPASymbol, .verbtable, .copyright, [data-type-block=\"definition.title.type.examples\"] > .cB-h, [data-type-block=\"definition.title.type.examples\"] > .ex-info, .type-example .credits, .cB.cB-n-w .h2_entry, .cB.cB-n-w *:has(> .extra-link) { display: none !important; } .content.definitions.dictionary { margin-bottom: 0 !important; } [data-type-block=\"definition.title.type.examples\"] > .titleExType { margin-top: 0 !important; } .res_cell_center { width: 100% !important; max-width: none !important; } .res_cell_center_content { padding: 0 !important; } .dc .cB.cB-n-w .entry_title { margin: 0 !important; } .columns-block { break-inside: avoid !important; } @media screen and (min-width: 640px) { .cB.cB-n-w .columns2 { column-count: 2 !important; } }",
    "ciyueNoLemma": true
  },
  {
    "dictName": "PONS (EN-DE)",
    "windowUrl": "https://en.pons.com/translate/english-german/<word>",
    "css": "body > *:not(:has(#dictionary)), body *:has(> main) > *:not(main), main > *:not(:has(#dictionary)), main *:has(> #TranslationLayout) > *:not(#TranslationLayout), #TranslationLayout *:has(> #translation-results) > *:not(#translation-results), #translation-results > *:not(:has(#dictionary)) { display: none !important; } [data-e2e=\"other-dictionaries\"], [data-slot=\"mpu\"], div:has(> [data-e2e=\"see-more-conjugations\"]), [data-e2e=\"translation-target\"] + div { display: none !important; } div:has(> div > [data-e2e=\"see-more-conjugations\"]) { max-height: none !important; } .container { max-width: none !important; } main, .main { display: block !important; } body, main, body *:has(> main), main *:has(> #TranslationLayout), #TranslationLayout, #TranslationLayout *:has(> #translation-results), #translation-results > *:has(#dictionary) { padding: 0 !important; margin: 0 !important; background: #fff !important; } #translation-results { padding: 50px 0 0 0 !important; margin: 0 !important; background: #fff !important; } .gap-4 { gap: 0 !important; } .py-4 { padding-block: 0 !important; }",
    "ciyueNoLemma": true
  },
  {
    "dictName": "Reverso (EN-DE)",
    "windowUrl": "https://dictionary.reverso.net/english-german/<word>",
    "css": "app-root > *:not(app-translation-page), app-translation-page > *:not(.translation-page__grid), .translation-page__grid > *:not(main), app-context-view-switch, .context-list__suggestions-container, .example-list__see-more-wrapper, .context-list__see-more-translations, .syn-ant-block__more, .translation-page__neighbor-wrapper, .translation-header__ads-container, app-ads-block { display: none !important; } main { padding-top: 35px !important; }",
    "noAdBlocker": true,
    "ciyueNoLemma": true
  },
  {
    "dictName": "DeepSeek Definition (zh-CN)",
    "prompt": "Please provide an analysis of \"<word>\"<language> with clear formatting (bold, italics, etc.). Strictly follow this output order:\n1. IPA and concise definitions\n2. Memory Aids (Etymology, roots, English cognates, or a brief mnemonic/association if etymology is unhelpful)\n3. Detailed definitions with examples (at least two examples per definition)\n4. Conjugations / inflections\n5. Related words with explanations\nPlease explain and reply in Simplified Chinese.",
    "promptWithContext": "Please provide an analysis of \"<word>\"<language> used in the context \"<sentence>\", with clear formatting (bold, italics, etc.). Strictly follow this output order:\n1. IPA and concise definitions (highlight the contextual meaning)\n2. Memory Aids (Etymology, roots, English cognates, or a brief mnemonic/association if etymology is unhelpful)\n3. Detailed definitions with examples (in context, at least two examples per definition)\n4. Conjugations / inflections\n5. Related words with explanations\nPlease explain and reply in Simplified Chinese.",
    "translationPrompt": "Please analyze the German sentence: \"<word>\". Follow this structure strictly:\n1. Full Sentence Translation: Provide an idiomatic translation.\n2. Vocabulary Breakdown (Meanings & Inflections):\n   - Nouns: Base form with article (der/die/das), plural form, meaning, and current case (Nom/Akk/Dat/Gen).\n   - Verbs: Infinitive, overall meaning, verb rection (e.g., + Dat, + an + Akk), tense/mood. For separable verbs (trennbare Verben), explicitly break down and explain the meaning of the prefix and the base verb separately, and show how they combine to form the overall meaning.\n   - Adjectives/Adverbs/Pronouns/Articles: Base form, meaning, and explain inflection endings (Deklination) if applicable.\n3. Sentence Structure & Grammar: Explain word order (V2 rule, Satzklammer, Nebensatz) and core grammar points.\n4. Model Sentence: Provide 1 natural example sentence applying the core grammar or verb pattern.\nPlease explain and reply in Simplified Chinese.",
    "windowUrl": "https://chat.deepseek.com",
    "css": ".ds-virtual-list > div:has(.ds-button) > div:last-child:not(:has(*)) { display: none !important; }",
    "inputSelector": "textarea",
    "submitButtonSelector": ".ds-button--primary:not(.ds-button--disabled)"
  },
  {
    "dictName": "Yuanbao Definition (zh-CN)",
    "prompt": "Please provide an analysis of \"<word>\"<language> with clear formatting (bold, italics, etc.). Strictly follow this output order:\n1. IPA and concise definitions\n2. Memory Aids (Etymology, roots, English cognates, or a brief mnemonic/association if etymology is unhelpful)\n3. Detailed definitions with examples (at least two examples per definition)\n4. Conjugations / inflections\n5. Related words with explanations\nPlease explain and reply in Simplified Chinese.",
    "promptWithContext": "Please provide an analysis of \"<word>\"<language> used in the context \"<sentence>\", with clear formatting (bold, italics, etc.). Strictly follow this output order:\n1. IPA and concise definitions (highlight the contextual meaning)\n2. Memory Aids (Etymology, roots, English cognates, or a brief mnemonic/association if etymology is unhelpful)\n3. Detailed definitions with examples (in context, at least two examples per definition)\n4. Conjugations / inflections\n5. Related words with explanations\nPlease explain and reply in Simplified Chinese.",
    "translationPrompt": "Please analyze the German sentence: \"<word>\". Follow this structure strictly:\n1. Full Sentence Translation: Provide an idiomatic translation.\n2. Vocabulary Breakdown (Meanings & Inflections):\n   - Nouns: Base form with article (der/die/das), plural form, meaning, and current case (Nom/Akk/Dat/Gen).\n   - Verbs: Infinitive, overall meaning, verb rection (e.g., + Dat, + an + Akk), tense/mood. For separable verbs (trennbare Verben), explicitly break down and explain the meaning of the prefix and the base verb separately, and show how they combine to form the overall meaning.\n   - Adjectives/Adverbs/Pronouns/Articles: Base form, meaning, and explain inflection endings (Deklination) if applicable.\n3. Sentence Structure & Grammar: Explain word order (V2 rule, Satzklammer, Nebensatz) and core grammar points.\n4. Model Sentence: Provide 1 natural example sentence applying the core grammar or verb pattern.\nPlease explain and reply in Simplified Chinese.",
    "windowUrl": "https://yuanbao.tencent.com",
    "css": "body {margin-top: 50px !important;}",
    "inputSelector": ".ql-editor",
    "isRichEditor": true,
    "submitButtonSelector": "#yuanbao-send-btn"
  },
  {
    "dictName": "ChatGPT Definition (zh-CN)",
    "prompt": "Please provide an analysis of \"<word>\"<language> with clear formatting (bold, italics, etc.). Strictly follow this output order:\n1. IPA and concise definitions\n2. Memory Aids (Etymology, roots, English cognates, or a brief mnemonic/association if etymology is unhelpful)\n3. Detailed definitions with examples (at least two examples per definition)\n4. Conjugations / inflections\n5. Related words with explanations\nPlease explain and reply in Simplified Chinese.",
    "promptWithContext": "Please provide an analysis of \"<word>\"<language> used in the context \"<sentence>\", with clear formatting (bold, italics, etc.). Strictly follow this output order:\n1. IPA and concise definitions (highlight the contextual meaning)\n2. Memory Aids (Etymology, roots, English cognates, or a brief mnemonic/association if etymology is unhelpful)\n3. Detailed definitions with examples (in context, at least two examples per definition)\n4. Conjugations / inflections\n5. Related words with explanations\nPlease explain and reply in Simplified Chinese.",
    "windowUrl": "https://chatgpt.com",
    "css": "body {margin-top: 50px !important;}",
    "inputSelector": "form div[contenteditable], #mobile-composer-prompt",
    "submitButtonSelector": "form button[type='submit'], form button[aria-label='Send'], form button[aria-label='Stop']",
    "translationPrompt": "Please analyze the German sentence: \"<word>\". Follow this structure strictly:\n1. Full Sentence Translation: Provide an idiomatic translation.\n2. Vocabulary Breakdown (Meanings & Inflections):\n   - Nouns: Base form with article (der/die/das), plural form, meaning, and current case (Nom/Akk/Dat/Gen).\n   - Verbs: Infinitive, overall meaning, verb rection (e.g., + Dat, + an + Akk), tense/mood. For separable verbs (trennbare Verben), explicitly break down and explain the meaning of the prefix and the base verb separately, and show how they combine to form the overall meaning.\n   - Adjectives/Adverbs/Pronouns/Articles: Base form, meaning, and explain inflection endings (Deklination) if applicable.\n3. Sentence Structure & Grammar: Explain word order (V2 rule, Satzklammer, Nebensatz) and core grammar points.\n4. Model Sentence: Provide 1 natural example sentence applying the core grammar or verb pattern.\nPlease explain and reply in Simplified Chinese."
  },
  {
    "dictName": "Claude Definition (zh-CN)",
    "prompt": "Please provide an analysis of \"<word>\"<language> with clear formatting (bold, italics, etc.). Strictly follow this output order:\n1. IPA and concise definitions\n2. Memory Aids (Etymology, roots, English cognates, or a brief mnemonic/association if etymology is unhelpful)\n3. Detailed definitions with examples (at least two examples per definition)\n4. Conjugations / inflections\n5. Related words with explanations\nPlease explain and reply in Simplified Chinese.",
    "promptWithContext": "Please provide an analysis of \"<word>\"<language> used in the context \"<sentence>\", with clear formatting (bold, italics, etc.). Strictly follow this output order:\n1. IPA and concise definitions (highlight the contextual meaning)\n2. Memory Aids (Etymology, roots, English cognates, or a brief mnemonic/association if etymology is unhelpful)\n3. Detailed definitions with examples (in context, at least two examples per definition)\n4. Conjugations / inflections\n5. Related words with explanations\nPlease explain and reply in Simplified Chinese.",
    "windowUrl": "https://claude.ai/chat",
    "inputSelector": "fieldset div[contenteditable]",
    "submitButtonSelector": "fieldset button[aria-label='Send message'], fieldset button[aria-label='Stop response']",
    "translationPrompt": "Please analyze the German sentence: \"<word>\". Follow this structure strictly:\n1. Full Sentence Translation: Provide an idiomatic translation.\n2. Vocabulary Breakdown (Meanings & Inflections):\n   - Nouns: Base form with article (der/die/das), plural form, meaning, and current case (Nom/Akk/Dat/Gen).\n   - Verbs: Infinitive, overall meaning, verb rection (e.g., + Dat, + an + Akk), tense/mood. For separable verbs (trennbare Verben), explicitly break down and explain the meaning of the prefix and the base verb separately, and show how they combine to form the overall meaning.\n   - Adjectives/Adverbs/Pronouns/Articles: Base form, meaning, and explain inflection endings (Deklination) if applicable.\n3. Sentence Structure & Grammar: Explain word order (V2 rule, Satzklammer, Nebensatz) and core grammar points.\n4. Model Sentence: Provide 1 natural example sentence applying the core grammar or verb pattern.\nPlease explain and reply in Simplified Chinese."
  },
  {
    "dictName": "Grok Definition (zh-CN)",
    "prompt": "Please provide an analysis of \"<word>\"<language> with clear formatting (bold, italics, etc.). Strictly follow this output order:\n1. IPA and concise definitions\n2. Memory Aids (Etymology, roots, English cognates, or a brief mnemonic/association if etymology is unhelpful)\n3. Detailed definitions with examples (at least two examples per definition)\n4. Conjugations / inflections\n5. Related words with explanations\nPlease explain and reply in Simplified Chinese.",
    "promptWithContext": "Please provide an analysis of \"<word>\"<language> used in the context \"<sentence>\", with clear formatting (bold, italics, etc.). Strictly follow this output order:\n1. IPA and concise definitions (highlight the contextual meaning)\n2. Memory Aids (Etymology, roots, English cognates, or a brief mnemonic/association if etymology is unhelpful)\n3. Detailed definitions with examples (in context, at least two examples per definition)\n4. Conjugations / inflections\n5. Related words with explanations\nPlease explain and reply in Simplified Chinese.",
    "windowUrl": "https://grok.com",
    "inputSelector": "form div[data-testid='chat-input'] div[contenteditable='true'].query-bar-editor, form div[contenteditable='true'].ProseMirror",
    "submitButtonSelector": "form button[type='submit'], form button[aria-label*='Send'], form button[aria-label*='Grok']",
    "translationPrompt": "Please analyze the German sentence: \"<word>\". Follow this structure strictly:\n1. Full Sentence Translation: Provide an idiomatic translation.\n2. Vocabulary Breakdown (Meanings & Inflections):\n   - Nouns: Base form with article (der/die/das), plural form, meaning, and current case (Nom/Akk/Dat/Gen).\n   - Verbs: Infinitive, overall meaning, verb rection (e.g., + Dat, + an + Akk), tense/mood. For separable verbs (trennbare Verben), explicitly break down and explain the meaning of the prefix and the base verb separately, and show how they combine to form the overall meaning.\n   - Adjectives/Adverbs/Pronouns/Articles: Base form, meaning, and explain inflection endings (Deklination) if applicable.\n3. Sentence Structure & Grammar: Explain word order (V2 rule, Satzklammer, Nebensatz) and core grammar points.\n4. Model Sentence: Provide 1 natural example sentence applying the core grammar or verb pattern.\nPlease explain and reply in Simplified Chinese."
  },
  {
    "dictName": "Gemini Definition (zh-CN)",
    "prompt": "Please provide an analysis of \"<word>\"<language> with clear formatting (bold, italics, etc.). Strictly follow this output order:\n1. IPA and concise definitions\n2. Memory Aids (Etymology, roots, English cognates, or a brief mnemonic/association if etymology is unhelpful)\n3. Detailed definitions with examples (at least two examples per definition)\n4. Conjugations / inflections\n5. Related words with explanations\nPlease explain and reply in Simplified Chinese.",
    "promptWithContext": "Please provide an analysis of \"<word>\"<language> used in the context \"<sentence>\", with clear formatting (bold, italics, etc.). Strictly follow this output order:\n1. IPA and concise definitions (highlight the contextual meaning)\n2. Memory Aids (Etymology, roots, English cognates, or a brief mnemonic/association if etymology is unhelpful)\n3. Detailed definitions with examples (in context, at least two examples per definition)\n4. Conjugations / inflections\n5. Related words with explanations\nPlease explain and reply in Simplified Chinese.",
    "windowUrl": "https://gemini.google.com/app",
    "isRichEditor": true,
    "inputSelector": "chat-window [contenteditable='true'], chat-window [role='textbox']",
    "submitButtonSelector": "chat-window gem-icon-button.send-button:has(mat-icon[data-mat-icon-name='arrow_upward'])",
    "translationPrompt": "Please analyze the German sentence: \"<word>\". Follow this structure strictly:\n1. Full Sentence Translation: Provide an idiomatic translation.\n2. Vocabulary Breakdown (Meanings & Inflections):\n   - Nouns: Base form with article (der/die/das), plural form, meaning, and current case (Nom/Akk/Dat/Gen).\n   - Verbs: Infinitive, overall meaning, verb rection (e.g., + Dat, + an + Akk), tense/mood. For separable verbs (trennbare Verben), explicitly break down and explain the meaning of the prefix and the base verb separately, and show how they combine to form the overall meaning.\n   - Adjectives/Adverbs/Pronouns/Articles: Base form, meaning, and explain inflection endings (Deklination) if applicable.\n3. Sentence Structure & Grammar: Explain word order (V2 rule, Satzklammer, Nebensatz) and core grammar points.\n4. Model Sentence: Provide 1 natural example sentence applying the core grammar or verb pattern.\nPlease explain and reply in Simplified Chinese."
  }
]
""";

/// A dictionary group made from built-in dictionaries, by name.
class DefaultPreset {
  final String name;
  final PresetRule rule;
  final List<String> dictionaries;

  const DefaultPreset(this.name, this.rule, this.dictionaries);
}

const _germanWords = [
  "PONS (DE-EN)",
  "Cambridge (DE-EN)",
  "Langenscheidt (DE-EN)",
  "Collins (DE-EN)",
  "Eudic German (zh-CN)",
  "DWDS (DE-DE)",
  "Duden (DE-DE)",
  "Verbformen (Dict)",
  "Verbformen (Forms)",
  "Reverso (DE-EN)",
  "DeepSeek Definition (zh-CN)",
];

const _germanSentences = [
  "DeepSeek Definition (zh-CN)",
  "Yuanbao Definition (zh-CN)",
  "ChatGPT Definition (zh-CN)",
  "Claude Definition (zh-CN)",
  "Grok Definition (zh-CN)",
  "Gemini Definition (zh-CN)",
];

const _englishToGerman = [
  "Cambridge (EN-DE)",
  "Langenscheidt (EN-DE)",
  "Collins (EN-DE)",
  "PONS (EN-DE)",
  "Reverso (EN-DE)",
];

/// Presets made with the built-in dictionaries. The first is switched to
/// after adding them.
const pnlDefaultPresets = [
  DefaultPreset(
    "德语查词",
    PresetRule(auto: true, kind: PresetTextKind.word, language: "de"),
    _germanWords,
  ),
  DefaultPreset(
    "德语查句",
    PresetRule(auto: true, kind: PresetTextKind.sentence, language: "de"),
    _germanSentences,
  ),
  DefaultPreset("英德查词", PresetRule(), _englishToGerman),
];

/// The built-in dictionaries.
List<ImportedWebDictionary> pnlDefaultDictionaries() =>
    parseDictionariezJson(pnlDefaultDictionariesJson).dictionaries;

class DefaultDictionariesResult {
  /// Dictionaries created now (ones with a name already in use are kept).
  final int added;

  /// Preset groups created now, by group id, with their rules.
  final Map<int, PresetRule> presets;

  const DefaultDictionariesResult(this.added, this.presets);
}

/// Adds the built-in dictionaries that are not there yet (matched by name)
/// and creates the presets that do not exist yet (matched by group name).
/// Existing dictionaries and groups are left as they are.
Future<DefaultDictionariesResult> addPnlDefaults(
  WebDictionaryService service,
  DictGroupDao groups,
) async {
  final ids = <String, int>{
    for (final dict in await service.list()) dict.name: dict.id,
  };
  var added = 0;
  for (final dict in pnlDefaultDictionaries()) {
    if (ids.containsKey(dict.name)) continue;
    ids[dict.name] = await service.create(dict.name, dict.config);
    added++;
  }
  final existingGroups = {
    for (final group in await groups.getAllGroups()) group.name,
  };
  final presets = <int, PresetRule>{};
  for (final preset in pnlDefaultPresets) {
    if (existingGroups.contains(preset.name)) continue;
    final groupId = await groups.addGroup(preset.name, [
      for (final name in preset.dictionaries) ?ids[name],
    ]);
    presets[groupId] = preset.rule;
  }
  return DefaultDictionariesResult(added, presets);
}
