import type { InputHTMLAttributes, ReactNode } from 'react'
import { X } from 'lucide-react'
import type { StudioField } from './config'
import type { FieldValue } from './draft'

type FieldProps = {
  id: string
  label: ReactNode
  hint?: string
  error?: string
  required?: boolean
}
type FieldAttributes = {
  id: string
  'aria-describedby'?: string
  'aria-invalid'?: true
  required?: boolean
}

export function Field({ id, label, hint, error, required, children }: FieldProps & {
  children: (attributes: FieldAttributes) => ReactNode
}) {
  const describedBy = [hint && `${id}-hint`, error && `${id}-error`].filter(Boolean).join(' ')
  return <div className="studio-field">
    <label className="studio-label" htmlFor={id}>{label}{required && <span aria-hidden="true"> *</span>}</label>
    {children({ id, 'aria-invalid': error ? true : undefined, 'aria-describedby': describedBy || undefined, required })}
    {hint && <small id={`${id}-hint`}>{hint}</small>}
    {error && <small className="studio-field__error" id={`${id}-error`}>{error}</small>}
  </div>
}

type StudioInputProps = FieldProps & Omit<InputHTMLAttributes<HTMLInputElement>, 'id' | 'children' | 'onChange'> & {
  value: string
  onChange: (value: string) => void
}

export function StudioInput({ id, label, hint, error, required, onChange, ...input }: StudioInputProps) {
  return <Field {...{ id, label, hint, error, required }}>{(attrs) => <input {...input} {...attrs} onChange={(event) => onChange(event.target.value)} />}</Field>
}

export function StudioSelect({ value, options, onChange, placeholder = 'Select an option', ...field }: FieldProps & {
  value: string
  options: readonly { value: string; label: string }[]
  onChange: (value: string) => void
  placeholder?: string
}) {
  return <Field {...field}>{(attrs) => <select {...attrs} value={value} onChange={(event) => onChange(event.target.value)}>
    <option value="">{placeholder}</option>
    {options.map(({ value, label }) => <option key={value} value={value}>{label}</option>)}
  </select>}</Field>
}

export function StudioCheckbox({ id, label, checked, required, error, onChange }: Omit<FieldProps, 'hint'> & {
  checked: boolean
  onChange: (checked: boolean) => void
}) {
  return <div className="studio-field">
    <label className="studio-choice" htmlFor={id}>
      <input id={id} type="checkbox" checked={checked} required={required} onChange={(event) => onChange(event.target.checked)}
        aria-invalid={error ? true : undefined} aria-describedby={error ? `${id}-error` : undefined} />
      <span>{label}</span>
    </label>
    {error && <small className="studio-field__error" id={`${id}-error`}>{error}</small>}
  </div>
}

export function StudioFileInput({ id, label, describedBy, accept, multiple, onFiles }: {
  id: string
  label: string
  describedBy?: string
  accept: string
  multiple?: boolean
  onFiles: (files: File[]) => void
}) {
  return <div className="studio-file-picker">
    <input id={id} className="sr-only" type="file" accept={accept} multiple={multiple} aria-describedby={describedBy} onChange={(event) => {
      onFiles(Array.from(event.target.files ?? []))
      event.target.value = ''
    }} />
    <label className="button button--outline" htmlFor={id}>{label}</label>
  </div>
}

const swatches = [
  { label: 'Burgundy', value: '#760f2b' },
  { label: 'Rose', value: '#b9737b' },
  { label: 'Ochre', value: '#b98536' },
  { label: 'Ivory', value: '#fcf8f2' },
  { label: 'Forest', value: '#344c3b' },
  { label: 'Midnight', value: '#25293e' },
]

export function DynamicField({ field, value, error, unit, onChange }: {
  field: StudioField
  value?: FieldValue
  error?: string
  unit?: string
  onChange: (value: FieldValue) => void
}) {
  const { id, label, type, hint, required, options = [], min, max, placeholder, validation } = field
  const props = { id: `studio-${id}`, label, hint, error, required }
  const text = typeof value === 'string' || typeof value === 'number' ? String(value) : ''
  const selected = Array.isArray(value) ? value : []

  if (type === 'select') return <StudioSelect {...props} value={text} options={options} placeholder={placeholder} onChange={onChange} />
  if (type === 'textarea') return <Field {...props}>{(attrs) => <textarea {...attrs} value={text} onChange={(event) => onChange(event.target.value)} rows={3} placeholder={placeholder} maxLength={validation?.maxLength ?? 2000} />}</Field>
  if (type === 'checkbox') return <StudioCheckbox {...props} checked={value === true} onChange={onChange} />
  if (type === 'radio' || type === 'multiselect') return <fieldset className="studio-field">
    <legend id={props.id} className="studio-label">{label}</legend>
    <div className="studio-choices">{options.map(({ value: option, label: optionLabel }, index) => <label key={option} className="studio-choice">
      <input
        id={`${props.id}-${index}`}
        type={type === 'radio' ? 'radio' : 'checkbox'}
        name={props.id}
        checked={type === 'radio' ? text === option : selected.includes(option)}
        required={type === 'radio' && required}
        aria-invalid={error ? true : undefined}
        aria-describedby={error ? `${props.id}-error` : undefined}
        onChange={(event) => onChange(type === 'radio' ? option : event.target.checked ? [...selected, option] : selected.filter((item) => item !== option))}
      />
      {optionLabel}
    </label>)}</div>
    {error && <small className="studio-field__error" id={`${props.id}-error`}>{error}</small>}
  </fieldset>

  if (type === 'colour') return <Field {...props} label={`${label} picker`}>{(attrs) => <div className="studio-swatches">
    {swatches.map((swatch) => <button type="button" key={swatch.value} className="studio-swatch" title={swatch.label}
      aria-label={`${label}: ${swatch.label}`} aria-pressed={text === swatch.value} onClick={() => onChange(swatch.value)}
      style={{ backgroundColor: swatch.value }} />)}
    <input {...attrs} type="color" value={/^#[0-9a-f]{6}$/i.test(text) ? text : '#760f2b'}
      onChange={(event) => onChange(event.target.value)} />
    {text && <button type="button" className="studio-swatch-reset" onClick={() => onChange('')} aria-label={`Clear ${label.toLowerCase()}`}><X size={16} /></button>}
    <small className="studio-swatch-value">{text ? text.toUpperCase() : 'Any colour'}</small>
  </div>}</Field>

  if (type === 'number' || type === 'measurement') return <StudioInput {...props} label={unit ? `${label} (${unit})` : label}
    value={text} type="number" min={min ?? (type === 'measurement' ? .01 : undefined)} max={max} placeholder={placeholder} step="any" onChange={(input) => onChange(input === '' ? '' : Number(input))} />
  if (type === 'date') return <StudioInput {...props} value={text} type="date" onChange={onChange} />
  return <StudioInput {...props} value={text} placeholder={placeholder} maxLength={validation?.maxLength ?? 2000} onChange={onChange} />
}
