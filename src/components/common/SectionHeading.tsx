export function SectionHeading({ title, copy, align = 'center' }: { title: string; copy?: string; align?: 'center' | 'left' }) {
  return <header className={`section-heading section-heading--${align}`}><h2>{title}</h2>{copy && <p>{copy}</p>}</header>
}
