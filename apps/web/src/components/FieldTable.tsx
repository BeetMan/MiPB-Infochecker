import type { ReactNode } from 'react';

export interface Field {
  label: string;
  value: ReactNode;
}

/** 简单的「字段 / 值」表格 */
export function FieldTable({ fields }: { fields: Field[] }) {
  return (
    <dl className="fields">
      {fields.map((field) => (
        <div className="field" key={field.label}>
          <dt>{field.label}</dt>
          <dd>{field.value}</dd>
        </div>
      ))}
    </dl>
  );
}
