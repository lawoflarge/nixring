import test from "node:test";
import assert from "node:assert/strict";
import { blocksCall } from "../web/call-example.js";

test("a single number, a one-digit range and a whitelist exception", () => {
  for (let n = 0; n < 10000; n++) {
    const ending = String(n).padStart(4, "0");
    const inRange = n >= 140 && n <= 149;
    assert.equal(blocksCall(ending, "one"), n === 143);
    assert.equal(blocksCall(ending, "range"), inRange);
    assert.equal(blocksCall(ending, "except"), inRange && n !== 142);
  }
});

test("a prefix must have exactly the requested number of trailing digits", () => {
  for (const ending of ["014", "01420", "014X", "00142", ""]) {
    assert.equal(blocksCall(ending, "range"), false);
  }
});
