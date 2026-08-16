import { useState } from "react";

const SEVERITIES = [
  { value: "SEV1", code: "SEV1", label: "Total outage" },
  { value: "SEV2", code: "SEV2", label: "Major degradation" },
  { value: "SEV3", code: "SEV3", label: "Partial impact" },
  { value: "SEV4", code: "SEV4", label: "Minor" },
];

const EMPTY = { title: "", service: "", severity: "SEV2", description: "" };

/**
 * Declaration form.
 *
 * Severity is a segmented control rather than a dropdown: at 3am the whole
 * scale should be visible at once, and picking the wrong level because the
 * list was collapsed is a real failure mode.
 */
export default function DeclareForm({ onDeclare, knownServices }) {
  const [form, setForm] = useState(EMPTY);
  const [error, setError] = useState(null);
  const [submitting, setSubmitting] = useState(false);

  const update = (field) => (event) =>
    setForm((current) => ({ ...current, [field]: event.target.value }));

  async function handleSubmit(event) {
    event.preventDefault();
    setError(null);

    const title = form.title.trim();
    const service = form.service.trim();

    if (title.length < 3) {
      setError("Describe what is happening in at least 3 characters.");
      return;
    }
    if (!service) {
      setError("Name the affected service.");
      return;
    }

    setSubmitting(true);
    try {
      await onDeclare({
        title,
        service,
        severity: form.severity,
        description: form.description.trim() || null,
      });
      // Service and severity persist: incidents cluster, and the next one is
      // usually against the same service.
      setForm((current) => ({ ...current, title: "", description: "" }));
    } catch (err) {
      setError(err.message);
    } finally {
      setSubmitting(false);
    }
  }

  return (
    <form className="declare" onSubmit={handleSubmit}>
      <h2 className="panel__title">Declare</h2>

      <div className="field">
        <label htmlFor="f-title">What is happening</label>
        <input
          id="f-title"
          type="text"
          maxLength={200}
          value={form.title}
          onChange={update("title")}
          placeholder="Checkout API returning 502s"
        />
      </div>

      <div className="field">
        <label htmlFor="f-service">Affected service</label>
        <input
          id="f-service"
          type="text"
          maxLength={100}
          value={form.service}
          onChange={update("service")}
          list="known-services"
          placeholder="checkout-api"
        />
        {/* Suggest services already in the log, so the same service is not
            recorded three ways and fragmented across the metrics. */}
        <datalist id="known-services">
          {knownServices.map((service) => (
            <option value={service} key={service} />
          ))}
        </datalist>
      </div>

      <fieldset className="field field--severity">
        <legend>Severity</legend>
        <div className="segments">
          {SEVERITIES.map(({ value, code, label }) => (
            <label
              className={`segment${form.severity === value ? " is-on" : ""}`}
              data-sev={value}
              key={value}
            >
              <input
                type="radio"
                name="severity"
                value={value}
                checked={form.severity === value}
                onChange={update("severity")}
              />
              <span className="segment__code">{code}</span>
              <span className="segment__label">{label}</span>
            </label>
          ))}
        </div>
      </fieldset>

      <div className="field">
        <label htmlFor="f-description">
          Detail <span className="hint">optional</span>
        </label>
        <textarea
          id="f-description"
          rows={3}
          maxLength={5000}
          value={form.description}
          onChange={update("description")}
          placeholder="What you know, and what you have ruled out."
        />
      </div>

      <button className="declare__go" type="submit" disabled={submitting}>
        {submitting ? "Declaring" : "Declare incident"}
      </button>

      {error && (
        <p className="declare__error" role="alert">
          {error}
        </p>
      )}
    </form>
  );
}
