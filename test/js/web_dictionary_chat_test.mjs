// Tests the chat page script in a browser-like DOM (jsdom).
// Run: cd test/js && npm install && node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { JSDOM } from "jsdom";

const dart = readFileSync(
  new URL(
    "../../lib/ui/core/word_display/web_dictionary_chat_script.dart",
    import.meta.url,
  ),
  "utf8",
);
const script = dart.slice(
  dart.indexOf("// BEGIN ciyue chat script"),
  dart.indexOf("// END ciyue chat script"),
);
assert.ok(script.length > 1000, "script found in the Dart file");

function page(html) {
  const dom = new JSDOM(`<!doctype html><body>${html}</body>`, {
    runScripts: "outside-only",
    pretendToBeVisual: true,
  });
  const { window } = dom;
  window.__ciyueChatReports = [];
  window.eval(script);
  return window;
}

// Reports are made in the page's realm; copy them out to compare.
const last = (w) => JSON.parse(JSON.stringify(w.__ciyueChatReports.at(-1)));

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

const base = {
  token: 1,
  text: "Explain \"Haus\"\n1. IPA <b>",
  input: "#box",
  submit: "",
  richEditor: false,
};

test("types into a textarea and announces it", async () => {
  const w = page(`<textarea id="box"></textarea>`);
  let inputs = 0;
  w.document.getElementById("box").addEventListener("input", () => inputs++);
  await w.__ciyueChat.fill(base);
  assert.equal(w.document.getElementById("box").value, base.text);
  assert.ok(inputs >= 1);
  assert.deepEqual(last(w), { event: "filled", token: 1 });
});

test("gets past a framework that tracks the value on the element", async () => {
  const w = page(`<textarea id="box"></textarea>`);
  const el = w.document.getElementById("box");
  const native = Object.getOwnPropertyDescriptor(
    w.HTMLTextAreaElement.prototype,
    "value",
  );
  // Like React: the element's own value property remembers what the
  // framework last saw, and input events only count when the real value
  // differs from it.
  let tracked = "";
  Object.defineProperty(el, "value", {
    configurable: true,
    get() {
      return native.get.call(this);
    },
    set(v) {
      tracked = v;
      native.set.call(this, v);
    },
  });
  let state = "";
  el.addEventListener("input", () => {
    const real = native.get.call(el);
    if (real !== tracked) {
      tracked = real;
      state = real;
    }
  });
  await w.__ciyueChat.fill(base);
  assert.equal(state, base.text);
});

test("fills a rich editor with one paragraph per line, escaped", async () => {
  const w = page(`<div id="box" contenteditable="true"></div>`);
  await w.__ciyueChat.fill({ ...base, richEditor: true });
  const html = w.document.getElementById("box").innerHTML;
  assert.equal(html, "<p>Explain \"Haus\"</p><p>1. IPA &lt;b&gt;</p>");
  assert.equal(w.__ciyueChatReports.at(-1).event, "filled");
});

test("waits for a box that appears later", async () => {
  const w = page(``);
  setTimeout(() => {
    const t = w.document.createElement("textarea");
    t.id = "box";
    w.document.body.appendChild(t);
  }, 600);
  await w.__ciyueChat.fill(base);
  assert.equal(w.document.getElementById("box").value, base.text);
  assert.equal(w.__ciyueChatReports.at(-1).event, "filled");
});

test("types again when the site clears the box while starting up", async () => {
  const w = page(`<textarea id="box"></textarea>`);
  const el = w.document.getElementById("box");
  let cleared = false;
  el.addEventListener("input", () => {
    if (!cleared) {
      cleared = true;
      setTimeout(() => (el.value = ""), 100);
    }
  });
  await w.__ciyueChat.fill(base);
  assert.equal(el.value, base.text);
  assert.equal(w.__ciyueChatReports.at(-1).event, "filled");
});

test("reports a missing box instead of waiting forever", async () => {
  const w = page(`<textarea id="other"></textarea>`);
  await w.__ciyueChat.fill({ ...base, timeout: 400 });
  assert.deepEqual(last(w), { event: "noInput", token: 1 });
});

test("a bad selector counts as a missing box", async () => {
  const w = page(`<textarea id="box"></textarea>`);
  await w.__ciyueChat.fill({ ...base, input: "[[", timeout: 200 });
  assert.equal(w.__ciyueChatReports.at(-1).event, "noInput");
});

test("filling never presses send", async () => {
  const w = page(`<textarea id="box"></textarea><button id="go">Go</button>`);
  let clicks = 0;
  let keys = 0;
  w.document.getElementById("go").addEventListener("click", () => clicks++);
  w.document.getElementById("box").addEventListener("keydown", () => keys++);
  await w.__ciyueChat.fill({ ...base, submit: "#go" });
  await sleep(200);
  assert.equal(clicks, 0);
  assert.equal(keys, 0);
});

test("send waits for the button to be enabled and presses it once", async () => {
  const w = page(
    `<textarea id="box"></textarea><button id="go" disabled>Go</button>`,
  );
  const go = w.document.getElementById("go");
  let clicks = 0;
  go.addEventListener("click", () => clicks++);
  await w.__ciyueChat.fill({ ...base, submit: "#go" });
  setTimeout(() => (go.disabled = false), 400);
  await w.__ciyueChat.send({ ...base, submit: "#go" });
  assert.equal(clicks, 1);
  assert.deepEqual(last(w), {
    event: "sent",
    token: 1,
    via: "button",
  });
});

test("send skips a button marked aria-disabled until it is usable", async () => {
  const w = page(
    `<textarea id="box"></textarea><div id="go" role="button" aria-disabled="true"></div>`,
  );
  const go = w.document.getElementById("go");
  let clicks = 0;
  go.addEventListener("click", () => clicks++);
  await w.__ciyueChat.fill({ ...base, submit: "#go" });
  setTimeout(() => go.setAttribute("aria-disabled", "false"), 300);
  await w.__ciyueChat.send({ ...base, submit: "#go" });
  assert.equal(clicks, 1);
});

test("send presses Enter in the box when there is no button", async () => {
  const w = page(`<textarea id="box"></textarea>`);
  const keys = [];
  w.document
    .getElementById("box")
    .addEventListener("keydown", (e) => keys.push(e.key));
  await w.__ciyueChat.fill(base);
  await w.__ciyueChat.send(base);
  assert.deepEqual(keys, ["Enter"]);
  assert.equal(w.__ciyueChatReports.at(-1).via, "enter");
});

test("send types the prompt again if the box was emptied", async () => {
  const w = page(`<textarea id="box"></textarea><button id="go">Go</button>`);
  const el = w.document.getElementById("box");
  let valueAtClick = null;
  w.document
    .getElementById("go")
    .addEventListener("click", () => (valueAtClick = el.value));
  await w.__ciyueChat.fill({ ...base, submit: "#go" });
  el.value = "";
  await w.__ciyueChat.send({ ...base, submit: "#go" });
  assert.equal(valueAtClick, base.text);
});

test("installing twice keeps one script", async () => {
  const w = page(`<textarea id="box"></textarea>`);
  const first = w.__ciyueChat;
  w.eval(script);
  assert.equal(w.__ciyueChat, first);
});
