import { Controller } from "@hotwired/stimulus"

// Quick search (Ctrl or ⌘ + K, or the button in the bar): a dialog with a filter field over pages,
// actions and the user's projects. The list loads from the server the first time the dialog opens
// (lazy Turbo Frame), the filtering happens here. Everything is a plain link, so Enter, arrows and
// Esc are the only keys to handle; without JavaScript the bar's links still reach every page.
export default class extends Controller {
  static targets = ["dialog", "input", "item", "status", "frame"]
  static values = { countTemplate: String, supplierTemplate: String }

  shortcut(event) {
    if ((event.ctrlKey || event.metaKey) && event.key.toLowerCase() === "k") {
      event.preventDefault()
      this.open()
    }
  }

  open() {
    if (!this.dialogTarget.open) this.dialogTarget.showModal()
    // Load the list now rather than waiting for the frame's own visibility check (lazy loading)
    if (this.hasFrameTarget && this.frameTarget.getAttribute("loading") === "lazy") this.frameTarget.loading = "eager"
    this.inputTarget.focus()
    this.inputTarget.select()
    this.filter()
  }

  close() {
    this.dialogTarget.close()
  }

  // A click on the dimmed backdrop (the dialog element itself) closes it
  backdrop(event) {
    if (event.target === this.dialogTarget) this.close()
  }

  // The list arrives (or changes) after the dialog was built: filter it as soon as it is there
  itemTargetConnected() {
    this.filter()
  }

  filter() {
    const query = this.inputTarget.value.trim().toLowerCase()
    let shown = 0
    this.itemTargets.forEach((link) => {
      const match = link.dataset.supplierSearch !== undefined ? query !== "" : (!query || link.dataset.search.includes(query))
      if (link.dataset.supplierSearch !== undefined && match) this.updateSupplierSearch(link)
      link.closest("li").hidden = !match
      if (match) shown += 1
    })
    // Headings of empty sections would only be noise
    this.element.querySelectorAll("[data-palette-section]").forEach((section) => {
      section.hidden = !section.querySelector("li:not([hidden])")
    })
    this.statusTarget.textContent = this.countTemplateValue.replace("__COUNT__", shown)
  }

  updateSupplierSearch(link) {
    const query = this.inputTarget.value.trim()
    link.href = `${link.dataset.baseHref}?query=${encodeURIComponent(query)}`
    link.querySelector("[data-label]").textContent = this.supplierTemplateValue.replace("__QUERY__", query)
  }

  // Enter in the field follows the first result; arrows move through the visible links
  navigate(event) {
    const links = this.itemTargets.filter((link) => !link.closest("li").hidden)
    if (links.length === 0) return

    const index = links.indexOf(document.activeElement)
    if (event.key === "ArrowDown") {
      event.preventDefault()
      links[Math.min(index + 1, links.length - 1)].focus()
    } else if (event.key === "ArrowUp") {
      event.preventDefault()
      if (index <= 0) this.inputTarget.focus()
      else links[index - 1].focus()
    } else if (event.key === "Enter" && document.activeElement === this.inputTarget) {
      event.preventDefault()
      links[0].click()
    }
  }
}
