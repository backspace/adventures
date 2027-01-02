// Progressive enhancement for the team emails field. Without JavaScript it
// is one email input that takes a comma-separated list. With it, each
// teammate gets their own email input, and the original becomes a hidden
// field holding the list the server receives. The "Add it" links in the
// team table add to these fields.
const SEPARATORS = /[\s,]+/;

function split(value) {
  return value.split(SEPARATORS).filter(Boolean);
}

function enhance(original) {
  const label = document.querySelector(`label[for="${original.id}"]`);
  const labelText = label ? label.textContent.trim() : "Team email";

  const list = document.createElement("div");
  list.className = "team-emails";
  list.setAttribute("role", "group");
  if (label) {
    label.id = label.id || `${original.id}_label`;
    list.setAttribute("aria-labelledby", label.id);
  }
  const describedBy = original.getAttribute("aria-describedby");
  if (describedBy) list.setAttribute("aria-describedby", describedBy);

  const addButton = document.createElement("button");
  addButton.type = "button";
  addButton.className = "button hollow small";
  addButton.textContent = "Add another email";

  const rows = () => Array.from(list.querySelectorAll("input"));
  let nextId = 0;

  function sync() {
    original.value = rows()
      .map((input) => input.value.trim())
      .filter(Boolean)
      .join(", ");

    // Clicking the label focuses the first teammate's field.
    if (label) label.htmlFor = rows()[0].id;

    rows().forEach((input, index) => {
      input.setAttribute("aria-label", `${labelText} ${index + 1}`);
      input.nextElementSibling.querySelector("button").setAttribute(
        "aria-label",
        `Remove ${labelText.toLowerCase()} ${index + 1}`
      );
    });
  }

  function addRow(value = "", after = null) {
    const row = document.createElement("div");
    row.className = "input-group";

    const input = document.createElement("input");
    input.type = "email";
    input.id = `${original.id}_${nextId++}`;
    input.className = "input-group-field";
    input.autocomplete = "off";
    input.value = value;
    input.dataset.testTeamEmail = "";
    input.addEventListener("input", sync);
    // Someone who types or pastes several addresses into one field gets
    // one field per address.
    input.addEventListener("change", () => {
      const [first, ...rest] = split(input.value);
      if (rest.length === 0) return;
      input.value = first;
      let previous = row;
      rest.forEach((email) => {
        previous = addRow(email, previous).closest(".input-group");
      });
      sync();
    });

    const buttonWrapper = document.createElement("div");
    buttonWrapper.className = "input-group-button";
    const remove = document.createElement("button");
    remove.type = "button";
    remove.className = "button secondary";
    remove.dataset.testRemoveTeamEmail = "";
    remove.textContent = "Remove";
    remove.addEventListener("click", () => {
      const all = rows();
      const index = all.indexOf(input);
      if (all.length === 1) {
        input.value = "";
        input.focus();
      } else {
        row.remove();
        const remaining = rows();
        remaining[Math.min(index, remaining.length - 1)].focus();
      }
      sync();
    });
    buttonWrapper.appendChild(remove);

    row.append(input, buttonWrapper);
    if (after) {
      after.after(row);
    } else {
      list.appendChild(row);
    }
    return input;
  }

  function emptyOrNewRow() {
    const all = rows();
    const last = all[all.length - 1];
    return last && last.value.trim() === "" ? last : addRow();
  }

  addButton.addEventListener("click", () => {
    emptyOrNewRow().focus();
    sync();
  });

  const emails = split(original.value);
  (emails.length ? emails : [""]).forEach((email) => addRow(email));

  original.type = "hidden";
  original.after(list, addButton);
  sync();

  return function addEmail(email) {
    const known = rows().some((input) => input.value.trim().toLowerCase() === email.toLowerCase());
    if (known) return;
    emptyOrNewRow().value = email;
    sync();
  };
}

document.addEventListener("DOMContentLoaded", () => {
  const original = document.querySelector("input[data-team-emails]");
  if (!original) return;

  const addEmail = enhance(original);

  document.querySelectorAll("[data-action=add-email]").forEach((link) => {
    link.addEventListener("click", () => {
      const email = link.closest("tr").querySelector(".email").textContent.trim();
      addEmail(email);
    });
  });
});
