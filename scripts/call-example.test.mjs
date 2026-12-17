import test from "node:test";
import assert from "node:assert/strict";
import { blocksCall } from "../web/call-example.js";

test("a single number, a one-digit range and a whitelist exception", () => {
  for (let n = 0; n < 10000; n++) {
    const ending = String(n).padStart(4, "0");
    const inRange = n >= 4210 && n <= 4219;
    assert.equal(blocksCall(ending, "one"), n === 4213);
    assert.equal(blocksCall(ending, "range"), inRange);
    assert.equal(blocksCall(ending, "except"), inRange && n !== 4217);
  }
});

test("a prefix must have exactly the requested number of trailing digits", () => {
  for (const ending of ["421", "42170", "421X", "04217", ""]) {
    assert.equal(blocksCall(ending, "range"), false);
  }
});
