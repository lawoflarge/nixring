import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { blocksCall } from "../web/call-example.js";

test("one or two exact entries, a one-digit range and a whitelist exception", () => {
  for (let n = 0; n < 10000; n++) {
    const ending = String(n).padStart(4, "0");
    const inRange = n >= 140 && n <= 149;
    assert.equal(blocksCall(ending, "one"), n === 143);
    assert.equal(blocksCall(ending, "pair"), n === 143 || n === 144);
    assert.equal(blocksCall(ending, "range"), inRange);
    assert.equal(blocksCall(ending, "except"), inRange && n !== 142);
  }
});

test("the free option uses two full numbers and leaves range controls to Pro", () => {
  const page = readFileSync(new URL("../web/block-number-ranges-iphone.html", import.meta.url), "utf8");
  assert.match(page, /value="pair"[^>]*>Block 0143 and 0144<b>Free<\/b>/);
  assert.match(page, /Free with ads for up to 10 custom numbers\. Ranges and new exceptions require Nixring Pro/);
  assert.match(page, /<b>Blocklist<\/b>.*<b>Numbers<\/b>.*\+ and the country code.*<b>Add<\/b>/);
  assert.match(page, /\+1 202 555 0143.*\+1 202 555 0144/);
});

test("both guides show their selected rule and its results without JavaScript", () => {
  for (const [file, initial] of [
    ["block-number-ranges-iphone.html", "pair"],
    ["de/nummernbereich-sperren-iphone.html", "range"],
  ]) {
    const page = readFileSync(new URL("../web/" + file, import.meta.url), "utf8");
    const example = page.split('id="call-example"')[1].split('class="call-disclosure"')[0];
    const [, stop, pass, missed] = example.match(/data-stop="([^"]+)" data-pass="([^"]+)" data-missed="(\w+)"/);
    assert.match(example, /<fieldset hidden>/);
    const selected = [...example.matchAll(/value="(\w+)" data-explanation="([^"]+)" checked/g)];
    assert.deepEqual(selected.map(match => match[1]), [initial]);
    assert.equal(example.match(/role="status" aria-atomic="true">([^<]+)/)[1], selected[0][2]);
    assert.equal(missed, String(blocksCall("0142", initial)));
    assert.equal(example.match(/<strong>([^<]+)/)[1], missed === "true" ? stop : pass);
    const calls = [...example.matchAll(/data-ending="(\d+)" data-blocked="(\w+)".*?<strong>([^<]+)/g)];
    assert.deepEqual(calls.map(match => match[1]).sort(), ["0123", "0142", "0143", "0144"]);
    for (const [, ending, blocked, label] of calls) {
      assert.equal(blocked, String(blocksCall(ending, initial)));
      assert.equal(label, blocked === "true" ? stop : pass);
    }
  }
});

test("a prefix must have exactly the requested number of trailing digits", () => {
  for (const ending of ["014", "01420", "014X", "00142", ""]) {
    assert.equal(blocksCall(ending, "range"), false);
  }
});
