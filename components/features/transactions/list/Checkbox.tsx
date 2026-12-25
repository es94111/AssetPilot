/** 只有方框的勾選。感應範圍是整格，方框本身 18。 */
export function Checkbox({ label, checked, partial = false, onChange }: { label: string; checked: boolean; partial?: boolean; onChange: () => void }) {
  return (
    <label className="tx-check">
      <input type="checkbox" data-ui="" aria-label={label} checked={checked} ref={(input) => { if (input) input.indeterminate = partial; }} onChange={onChange} />
    </label>
  );
}
