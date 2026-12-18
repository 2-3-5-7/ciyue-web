// ciyue-web: the page script that types a prompt into a chat site.
//
// The script is plain JavaScript in a raw string so the same text can be
// tested in a browser-like DOM (test/js/web_dictionary_chat_test.mjs reads
// it straight out of this file between the BEGIN and END markers).

import "dart:convert";

/// Installs `window.__ciyueChat` with two functions:
///
/// - `fill(options)` waits for the input box, types `options.text` into it
///   and reports `{event: "filled"}`, or `{event: "noInput"}` when the box
///   never appears.
/// - `send(options)` makes sure the text is still there, then presses the
///   send button (or Enter in the box) once and reports `{event: "sent"}`.
///
/// Reports go to the `WebDictionaryChat` JavaScript handler with the
/// `options.token` they were started with, so the app can ignore reports
/// from an earlier lookup. Nothing is ever sent unless `send` is called.
const webDictionaryChatScript = r"""
// BEGIN ciyue chat script
(function () {
  if (window.__ciyueChat) return;

  function report(message) {
    try {
      var bridge = window.flutter_inappwebview;
      if (bridge && bridge.callHandler) {
        bridge.callHandler('WebDictionaryChat', JSON.stringify(message));
      }
    } catch (e) {}
    if (window.__ciyueChatReports) window.__ciyueChatReports.push(message);
  }

  function wait(ms) {
    return new Promise(function (resolve) { setTimeout(resolve, ms); });
  }

  function find(selector) {
    try {
      return document.querySelector(selector);
    } catch (e) {
      return null;
    }
  }

  async function waitFor(selector, timeout, accept) {
    var waited = 0;
    while (true) {
      var el = find(selector);
      if (el && (!accept || accept(el))) return el;
      if (waited >= timeout) return null;
      await wait(200);
      waited += 200;
    }
  }

  function isRich(el, hint) {
    if (el.isContentEditable) return true;
    var editable = el.getAttribute && el.getAttribute('contenteditable');
    if (editable !== null && editable !== undefined && editable !== 'false') {
      return true;
    }
    return !!hint && el.tagName !== 'TEXTAREA' && el.tagName !== 'INPUT';
  }

  function currentText(el, rich) {
    var text = rich ? (el.innerText || el.textContent || '') : (el.value || '');
    return text.replace(/\s+/g, ' ').trim();
  }

  // Compared without whitespace: editors turn line breaks into paragraphs,
  // which some DOMs read back with no space between them.
  function holds(el, rich, text) {
    var want = text.replace(/\s+/g, '');
    var have = currentText(el, rich).replace(/\s+/g, '');
    if (!want) return !have;
    return have.indexOf(want.slice(0, 40)) !== -1;
  }

  function escapeHtml(text) {
    return text
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;');
  }

  function typePlain(el, text) {
    // Frameworks such as React watch the element's own value property, so
    // the value is set through the prototype's setter and then announced.
    var proto = Object.getPrototypeOf(el);
    var descriptor = null;
    while (proto && !descriptor) {
      descriptor = Object.getOwnPropertyDescriptor(proto, 'value');
      proto = Object.getPrototypeOf(proto);
    }
    if (descriptor && descriptor.set) {
      descriptor.set.call(el, text);
    } else {
      el.value = text;
    }
    el.dispatchEvent(new Event('input', { bubbles: true }));
    el.dispatchEvent(new Event('change', { bubbles: true }));
  }

  function typeRich(el, text) {
    el.focus();
    var done = false;
    try {
      var selection = window.getSelection();
      var range = document.createRange();
      range.selectNodeContents(el);
      selection.removeAllRanges();
      selection.addRange(range);
      if (document.execCommand) {
        done = document.execCommand('insertText', false, text);
      }
    } catch (e) {
      done = false;
    }
    if (done && holds(el, true, text)) return;
    // Editors that ignore insertText get one paragraph per line.
    el.innerHTML = text
      .split('\n')
      .map(function (line) {
        return '<p>' + (line ? escapeHtml(line) : '<br>') + '</p>';
      })
      .join('');
    el.dispatchEvent(new Event('input', { bubbles: true }));
  }

  function type(el, text, richHint) {
    var rich = isRich(el, richHint);
    if (rich) {
      typeRich(el, text);
    } else {
      el.focus();
      typePlain(el, text);
    }
    return rich;
  }

  function usable(el) {
    if (el.disabled) return false;
    var aria = el.getAttribute && el.getAttribute('aria-disabled');
    return aria !== 'true';
  }

  async function fill(options) {
    var token = options.token;
    var el = await waitFor(options.input, options.timeout || 15000);
    if (!el) {
      report({ event: 'noInput', token: token });
      return;
    }
    // Chat sites often finish starting up after the box appears and clear
    // it again, so check a moment later and type again if needed.
    for (var attempt = 0; attempt < 4; attempt++) {
      el = find(options.input) || el;
      var rich = type(el, options.text, options.richEditor);
      await wait(attempt === 0 ? 450 : 700);
      el = find(options.input) || el;
      if (holds(el, rich, options.text)) {
        report({ event: 'filled', token: token });
        return;
      }
    }
    report({ event: 'fillFailed', token: token });
  }

  async function send(options) {
    var token = options.token;
    var el = find(options.input);
    if (!el) {
      report({ event: 'noInput', token: token });
      return;
    }
    var rich = isRich(el, options.richEditor);
    if (!holds(el, rich, options.text)) {
      rich = type(el, options.text, options.richEditor);
      await wait(300);
    }
    if (options.submit) {
      var button = await waitFor(options.submit, 5000, usable);
      if (button) {
        button.click();
        report({ event: 'sent', token: token, via: 'button' });
        return;
      }
    }
    el.focus();
    var init = {
      key: 'Enter',
      code: 'Enter',
      keyCode: 13,
      which: 13,
      bubbles: true,
      cancelable: true,
    };
    el.dispatchEvent(new KeyboardEvent('keydown', init));
    el.dispatchEvent(new KeyboardEvent('keypress', init));
    el.dispatchEvent(new KeyboardEvent('keyup', init));
    report({ event: 'sent', token: token, via: 'enter' });
  }

  window.__ciyueChat = { fill: fill, send: send };
})();
// END ciyue chat script
""";

/// The options both page functions take.
Map<String, Object> webDictionaryChatOptions({
  required int token,
  required String text,
  required String inputSelector,
  required String submitSelector,
  required bool richEditor,
}) => {
  "token": token,
  "text": text,
  "input": inputSelector,
  "submit": submitSelector,
  "richEditor": richEditor,
};

/// JavaScript that installs the page script if needed and calls
/// `__ciyueChat.<function>` with [options].
String webDictionaryChatCall(String function, Map<String, Object> options) {
  assert(function == "fill" || function == "send");
  return "$webDictionaryChatScript\n"
      "window.__ciyueChat.$function(${jsonEncode(options)});\n"
      "true;";
}
