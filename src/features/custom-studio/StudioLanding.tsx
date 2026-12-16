import { Breadcrumbs } from '../seo/Breadcrumbs'
import { ArrowDown, ArrowRight } from 'lucide-react'
import { Link } from 'react-router-dom'
import { Button } from '../../components/common/Button'
import { usePageMeta } from '../../hooks/usePageMeta'
import { storageService } from '../../services/storage'
import { studioPath } from './config'
import { useStudioConfiguration } from './api'
import './studio.css'

const description = 'Discover personalised fashion crafted according to your individual preferences, measurements and design requirements.'
const waysToStart = [
  {
    title: 'Customise an existing product', image: '/images/look.webp',
    copy: 'Start with a piece from the collection. Tell us how you’d like to adapt its colour, fabric, finish or fit.',
    action: 'Choose a catalogue piece', path: 'customise',
  },
  {
    title: 'Create your own design', image: '/images/editorial.webp',
    copy: 'Start with a sketch, a fabric or an idea. Build a brief that captures the details you want to bring together.',
    action: 'Start a new design', path: 'create-design',
  },
]

const process = [
  ['Choose a starting point', 'Pick a catalogue piece or describe an original design.'],
  ['Make it personal', 'Add colours, design details, measurements and references where they apply.'],
  ['Review your brief', 'Check the details, intended delivery date and budget in one place.'],
]

const benefits = [
  ['Details of your choosing', 'Specify the colours, materials and finishes that suit your piece.'],
  ['Sizing that suits your brief', 'Share a standard size or use the measurement guide for a custom fit.'],
  ['A place for inspiration', 'Keep sketches, photographs and notes together alongside your specifications.'],
]

const faqs = [
  ['Can I customise a product I saw in the shop?', 'Open a product marked “Customise This Product” or select an eligible piece in the studio. The original listing stays beside your brief for comparison.'],
  ['Do I need measurements or a sketch to start?', 'You can leave measurements and references open. If the piece needs sizing, the form offers standard sizes, a measurement guide and custom measurements.'],
  ['What reference files can I include?', 'You can add up to 10 JPG, JPEG, PNG, WebP or PDF files, up to 10 MB each. Add a description to indicate which details you’d like to use.'],
  ['How do I know the final price or delivery time?', 'Use the brief to share your expected budget and dates. Pricing, feasibility and delivery timing can be discussed through the enquiry page.'],
]

export default function StudioLanding() {
  const breadcrumbs = [{name:'Home',path:'/'},{name:'Custom Studio',path:'/custom-studio'}]
  usePageMeta('Custom Studio', description,{breadcrumbs})
  const configuration = useStudioConfiguration()
  const categories = configuration.data?.categories ?? []

  return <div className="studio-landing">
    <section className="studio-hero" aria-labelledby="studio-heading">
      <div className="studio-hero__copy">
        <Breadcrumbs items={breadcrumbs}/><h1 id="studio-heading">Designed by You.<br /><em>Crafted for You.</em></h1>
        <p className="studio-hero__brand">Factory1800 Custom Studio</p>
        <p>{description}</p>
        <div className="studio-actions">
          <Button to={`${studioPath}/request`}>Start Customising <ArrowRight aria-hidden="true" /></Button>
          <a className="studio-hero__anchor" href="#studio-options">Explore Customisation <ArrowDown size={15} aria-hidden="true" /></a>
        </div>
      </div>
      <div className="studio-hero__photo"><img src="/images/optimized/hero-3-1672.webp" alt="Model in a champagne saree with a burgundy border" width={1672} height={941} fetchPriority="high" /></div>
    </section>

    <section id="studio-options" className="shell section studio-options" aria-labelledby="studio-options-heading">
      <h2 id="studio-options-heading">Two ways to begin</h2>
      <div className="studio-options__grid">
        {waysToStart.map(({ title, image, copy, action, path }) => <article key={path}>
          <img src={image} alt="" width={595} height={652} loading="lazy" />
          <div><h3>{title}</h3><p>{copy}</p><Link className="studio-editorial-link" to={`${studioPath}/${path}`}>{action} <ArrowRight size={18} aria-hidden="true" /></Link></div>
        </article>)}
      </div>
    </section>

    <section className="studio-categories">
      <div className="shell section studio-categories__layout">
        <div><h2>Customisation categories</h2><p>Choose a category to start an original design brief.</p></div>
        {configuration.isPending && <p role="status">Loading categories…</p>}
        {configuration.isError && <p role="alert">Categories could not be loaded. <button className="text-link" type="button" onClick={() => void configuration.refetch()}>Retry</button></p>}
        {configuration.isSuccess && !categories.length && <p>Customisation requests are currently unavailable.</p>}
        <ul>{categories.map(({ id, label, imagePath }) => <li key={id}>
          <Link to={`${studioPath}/create-design?category=${id}`}>{imagePath && <img className="studio-landing-category-image" src={storageService.publicUrl('category-images',imagePath)} alt="" loading="lazy"/>}{label}<ArrowRight size={16} aria-hidden="true" /></Link>
        </li>)}</ul>
      </div>
    </section>

    <section className="shell section studio-process">
      <h2>How it works</h2>
      <ol>{process.map(([title, text]) => <li key={title}><h3>{title}</h3><p>{text}</p></li>)}</ol>
    </section>

    <section className="studio-benefits">
      <div className="shell section">
        <h2>Make it yours</h2>
        <dl>{benefits.map(([title, text]) => <div key={title}><dt>{title}</dt><dd>{text}</dd></div>)}</dl>
      </div>
    </section>

    <section className="shell section studio-wedding">
      <img src="/images/story.webp" alt="Two women in coordinated occasion sarees" width={595} height={652} loading="lazy" />
      <div><h2>Wedding and bulk customisation</h2><p>Planning a bridal party, a family celebration or a group order? Tell us how many pieces you need, what should coordinate and when you need them.</p>
        <Button to="/contact" variant="outline">Enquire about a group order <ArrowRight aria-hidden="true" /></Button>
      </div>
    </section>

    <section className="shell section studio-faq">
      <h2>Frequently asked questions</h2>
      <div>
        {faqs.map(([question, answer]) => <details key={question}><summary>{question}</summary><p>{answer}</p></details>)}
        <details><summary>Can I submit my request online?</summary><p>Yes. Sign in to submit your brief and track it in My Custom Orders.</p></details>
      </div>
    </section>

    <section className="studio-contact">
      <div className="shell section">
        <h2>Have something in mind?</h2>
        <p>Contact us to ask about fabrics, sizing, timing or an idea you’d like to discuss.</p>
        <Button to="/contact" variant="outline">Contact and enquiries <ArrowRight aria-hidden="true" /></Button>
      </div>
    </section>
  </div>
}
