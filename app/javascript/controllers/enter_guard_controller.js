import { Controller } from "@hotwired/stimulus"

// Enter in a field of a form that does something big (create a project, send it for approval) does not send it:
// only a click on its button does. A textarea keeps its new lines, and Enter that confirms a Japanese or other IME
// composition is left alone.
export default class extends Controller {
  guard(event) {
    if (event.key !== "Enter" || event.isComposing) return

    const field = event.target
    if (field.tagName === "TEXTAREA" || field.tagName === "BUTTON" || field.type === "submit") return

    event.preventDefault()
  }
}
