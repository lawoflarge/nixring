// These are fictional endings. The hidden prefix is identical for all four calls.
export function blocksCall(ending, mode) {
  if (mode === "one") return ending === "4213";
  if (mode === "except" && ending === "4217") return false;
  return /^421[0-9]$/.test(ending);
}

export function connectCalls(scene) {
  const choices = scene.querySelector("fieldset");
  const phone = scene.querySelector(".handset strong");
  const lines = scene.querySelectorAll("[data-ending]");
  const result = scene.querySelector("[role=status]");

  function render() {
    const rule = choices.querySelector(":checked");
    for (const line of lines) {
      const blocked = blocksCall(line.dataset.ending, rule.value);
      line.dataset.blocked = String(blocked);
      line.querySelector("strong").textContent = blocked ? scene.dataset.stop : scene.dataset.pass;
    }
    const blocked = blocksCall("4217", rule.value);
    scene.dataset.missed = String(blocked);
    phone.textContent = blocked ? scene.dataset.stop : scene.dataset.pass;
    result.textContent = rule.dataset.explanation;
  }

  choices.addEventListener("change", render);
  render();
  choices.hidden = false;
}

if (typeof document !== "undefined") connectCalls(document.getElementById("call-example"));
