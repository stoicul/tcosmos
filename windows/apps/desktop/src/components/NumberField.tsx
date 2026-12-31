import React, { useEffect, useState } from "react";

interface Props {
  id: string;
  value: number;
  min: number;
  max: number;
  step?: number;
  onCommit: (value: number) => void;
}

/**
 * Number input that keeps what is being typed and applies it once it is in range, so
 * entering "14" is not rewritten after the "1". Out-of-range values are clamped on blur.
 */
export const NumberField: React.FC<Props> = ({ id, value, min, max, step, onCommit }) => {
  const [draft, setDraft] = useState(String(value));

  useEffect(() => {
    setDraft(String(value));
  }, [value]);

  return (
    <input
      id={id}
      type="number"
      min={min}
      max={max}
      step={step}
      value={draft}
      onChange={(e) => {
        setDraft(e.target.value);
        const next = Number(e.target.value);
        if (e.target.value !== "" && next >= min && next <= max) onCommit(next);
      }}
      onBlur={() => {
        const next = draft === "" ? value : Math.min(max, Math.max(min, Number(draft)));
        setDraft(String(next));
        if (next !== value) onCommit(next);
      }}
    />
  );
};
