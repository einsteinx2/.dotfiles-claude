## UI text: do not explain the interface

Nobody reads explanations in an interface. They add clutter and hide the text that matters. This
rule covers each text that a user sees in an app: a screen, a dialog, a form, a menu, an empty
state, a toast, and a mockup of one of these. An accessibility label is not an explanation: keep
it.

**The default is no explanation.** A label, a title, a value, and the name of a button say it.

Do not write:

- What the app keeps, clears, or changes after an action, and why. This includes the fields of a
  form that a user filled in and did not save.
- How a feature works, or why a design choice was made.
- A sentence that repeats the title, the label, or the button beside it.
- A subtitle, a helper text, or a footnote that a user can do without.
- Reassurance or an introduction ("You can always change this later", "Here you can…").

**A dialog** has a short title that asks the question, the facts that the user needs for the
answer (names, amounts), and buttons that name the action.

| Wrong | Right |
|-------|-------|
| Title: "Move this draft?" Text: "You started a draft that is not sent yet. The title, the text, and the recipients stay. You can move it back at any time." Buttons: "Cancel", "OK" | Title: "Move this draft to another workspace?" Text: "Home → Work". Buttons: "Stay in Home", "Move to Work" |

**Keep a text only if the user makes a wrong or a harmful choice without it:**

- An action that deletes saved data, that cannot be undone, or that costs money: name the
  consequence in one short sentence, if the title and the buttons do not name it.
- An error: say what failed and what to do next.
- An unusual format or limit of a field, if the field cannot show it.
- A text that a law, a license, or a safety rule of the project asks for.

How to apply:

- If the project has its own rule for UI text, follow that rule.
- Write the UI with no helper text first. Add a text only for a case of the list above.
- If a control needs a sentence to be clear, change its label, its icon, or its position first.
- In doubt, leave the text out.
- When you change a screen, remove each explanation that this rule does not keep from the part
  that you change.
- Put the explanation for the developer in the plan, the commit message, or the report, not in the
  interface.
