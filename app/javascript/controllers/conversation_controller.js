import { Controller } from "@hotwired/stimulus"

// The Conversation page: a message that arrives live while the page is on screen is read as it arrives,
// so the bell does not count it. The server marks the project's message notifications as read; the
// bell then updates itself (Turbo Stream). A message that arrives while the tab is hidden waits until
// the tab is shown again.
export default class extends Controller {
  static values = { readUrl: String }

  connect() {
    this.pending = false
    this.observer = new MutationObserver(() => this.messageArrived())
    this.observer.observe(this.element, { childList: true })
    this.onVisible = () => { if (document.visibilityState === "visible" && this.pending) this.markRead() }
    document.addEventListener("visibilitychange", this.onVisible)
  }

  disconnect() {
    this.observer?.disconnect()
    document.removeEventListener("visibilitychange", this.onVisible)
    clearTimeout(this.timer)
  }

  messageArrived() {
    this.pending = true
    clearTimeout(this.timer)
    this.timer = setTimeout(() => { if (document.visibilityState === "visible") this.markRead() }, 400)
  }

  markRead() {
    this.pending = false
    fetch(this.readUrlValue, {
      method: "PATCH",
      headers: { "X-CSRF-Token": document.querySelector("meta[name=csrf-token]")?.content, Accept: "text/plain" },
      credentials: "same-origin"
    })
  }
}
