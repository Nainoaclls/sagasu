import { Controller } from "@hotwired/stimulus"

// The exchange rates of the project form: each rate says "1 USD = [ ] <budget currency>". When the buyer picks
// another budget currency, the unit follows and the row of the budget currency itself is hidden (it has no rate).
export default class extends Controller {
  static targets = ["row", "unit"]

  update(event) {
    const budget = event.target.value
    this.unitTargets.forEach((unit) => { unit.textContent = budget })
    this.rowTargets.forEach((row) => { row.classList.toggle("d-none", row.dataset.currency === budget) })
  }
}
