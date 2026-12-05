import { Controller } from "@hotwired/stimulus";
export default class extends Controller {
  static targets = ["account"];
  toggleAll(event) {
    for (const account of this.accountTargets) account.checked = event.target.checked;
  }
}
