import { Controller } from "@hotwired/stimulus";

export default class extends Controller {
  static targets = ["kind", "purpose", "jewelry", "checkbox"];
  static values = { purposes: Object };

  connect() { this.refresh(); }

  refresh() {
    const kind = this.kindTarget.value;
    const show = kind === "personal_jewelry";
    this.jewelryTarget.hidden = !show;
    this.checkboxTarget.disabled = !show;
    if (!show) this.checkboxTarget.checked = false;
    const allowed = this.purposesValue[kind] || [];
    for (const option of this.purposeTarget.options) {
      option.disabled = option.value !== "" && !allowed.includes(option.value);
    }
    if (this.purposeTarget.selectedOptions[0]?.disabled) this.purposeTarget.value = "";
    if (allowed.length === 1 && !this.purposeTarget.value) this.purposeTarget.value = allowed[0];
  }
}
