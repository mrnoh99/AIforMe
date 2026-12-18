import test from "node:test";
import assert from "node:assert/strict";
import { classify, rank } from "./router.mjs";

test("device action → siri", () => {
  const c = classify("내일 아침 7시 알람 맞춰줘");
  assert.equal(c.capability, "deviceAction");
  assert.deepEqual(rank(c.capability), ["siri"]);
});
test("coding → claude first", () => assert.equal(rank(classify("파이썬 함수 버그 고쳐줘").capability)[0], "claude"));
test("ambiguous has zero confidence", () => assert.equal(classify("안녕").confidence, 0));
