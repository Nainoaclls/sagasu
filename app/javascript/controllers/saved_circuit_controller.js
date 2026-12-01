import { Controller } from "@hotwired/stimulus"

// Picking a saved circuit fills the submission form: the approvers (in their order) and parallel or sequence.
// Without JavaScript the choice is still taken into account when the form is sent (ApprovalsController#create).
export default class extends Controller {
  choose(event) {
    const option = event.target.selectedOptions[0]
    if (!option || !option.value) return

    const ids = JSON.parse(option.dataset.approvers || "[]").map(String)
    const form = this.element.closest("form")
    const select = form.querySelector("#approval_approver_ids")
    if (select && select.tomselect) {
      select.tomselect.setValue(ids)
    } else if (select) {
      Array.from(select.options).forEach((choice) => { choice.selected = ids.includes(choice.value) })
    }

    const radio = form.querySelector(`input[name='approval[circuit]'][value='${option.dataset.circuit}']`)
    if (radio) radio.checked = true
  }
}