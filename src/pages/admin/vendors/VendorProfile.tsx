import { useState, type ReactNode } from 'react'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import { Download, ExternalLink } from 'lucide-react'
import { Link, useParams, useSearchParams } from 'react-router-dom'
import {
  vendorAdmin, vendorQueryKey, type CategoryVerification, type EvidenceAction, type VendorAction, type VendorProfile,
} from '../../../services/vendorAdmin'
import { VendorDialog, VendorEmpty, VendorHeading, VendorLoading, VendorLogo, VendorRefresh, VendorStatusBadge, VendorTable } from './shared'
import { vendorDate, vendorDateInput } from './format'
import { VendorCategoryReview } from './VendorCategoryReview'

const tabs = {
  overview: 'Overview',
  business: 'Business Information',
  categories: 'Categories',
  addresses: 'Addresses',
  documents: 'Documents',
  bank: 'Bank Details',
  agreements: 'Agreements',
  activity: 'Activity History',
} as const

const accountActions = {
  start: 'Start review',
  approve: 'Approve vendor',
  corrections: 'Request corrections or documents',
  reject: 'Reject vendor',
  suspend: 'Suspend vendor',
  reactivate: 'Reactivate vendor',
} as const

const evidenceActions = {
  approve_category: 'Approve category',
  request_category_corrections: 'Request Corrections',
  verify_document: 'Verify document',
  reject_document: 'Reject document',
  replace_document: 'Request replacement',
} as const

type Action = { operation: VendorAction } | { operation: EvidenceAction; evidence: string; expiryRequired?: boolean }
type Tab = keyof typeof tabs

function ReviewDialog({ vendor, action, close }: { vendor: string; action: Action; close: () => void }) {
  const client = useQueryClient()
  const [note,setNote] = useState('')
  const [expiresOn,setExpiresOn] = useState('')
  const [attest,setAttest] = useState(false)
  const [busy,setBusy] = useState(false)
  const [error,setError] = useState('')
  const label = 'evidence' in action ? evidenceActions[action.operation] : accountActions[action.operation]
  const approval = action.operation==='approve'
  const verifying = 'evidence' in action && action.operation==='verify_document'
  const expiryRequired = verifying && action.expiryRequired
  const noteRequired = 'evidence' in action
    ? ['reject_document','replace_document','request_category_corrections'].includes(action.operation)
    : action.operation !== 'start'

  async function confirm() {
    setBusy(true)
    setError('')
    try {
      if ('evidence' in action) await vendorAdmin.reviewEvidence(vendor,action.evidence,action.operation,note,verifying ? expiresOn || null : null)
      else await vendorAdmin.review(vendor,action.operation,note,attest)
      await client.invalidateQueries({ queryKey: vendorQueryKey })
      close()
    } catch (problem) {
      setError(problem instanceof Error ? problem.message : 'Review action failed.')
      setBusy(false)
    }
  }

  return <VendorDialog title={label} close={close} busy={busy}>
    <form onSubmit={event=>{event.preventDefault();void confirm()}}>
      <label className="admin-field">Remarks {noteRequired ? '(required)' : '(optional)'}
        <textarea value={note} onChange={event=>setNote(event.target.value)} required={noteRequired} maxLength={2000} disabled={busy} />
      </label>
      {verifying && <label className="admin-field">Document expiry date {expiryRequired ? '(required)' : '(if shown on the document)'}
        <input type="date" value={expiresOn} min={vendorDateInput(new Date())} required={expiryRequired}
          onChange={event=>setExpiresOn(event.target.value)} disabled={busy} />
      </label>}
      {approval && <label><input type="checkbox" checked={attest} onChange={event=>setAttest(event.target.checked)} required disabled={busy} />
        {' '}I checked the business details, the applicable tax and category evidence, the bank account evidence, and agreement acceptance.
      </label>}
      {action.operation==='corrections' && <p>The vendor will receive the remarks and can edit and resubmit onboarding.</p>}
      {action.operation==='request_category_corrections' && <p>The vendor will receive the instructions for this category request.</p>}
      {error && <p role="alert" className="admin-error">{error}</p>}
      <div className="admin-vendor-actions">
        <button type="button" className="admin-button" onClick={close} disabled={busy}>Cancel</button>
        <button type="submit" className="admin-button primary" disabled={busy || (approval&&!attest) || (noteRequired&&!note.trim()) || (expiryRequired&&!expiresOn)}>
          {busy?'Saving…':label}
        </button>
      </div>
    </form>
  </VendorDialog>
}

function DocumentDialog({ document, close }: { document: VendorProfile['documents'][number]; close: () => void }) {
  const [error,setError] = useState('')
  const [downloading,setDownloading] = useState(false)
  const preview = useQuery({
    queryKey: [...vendorQueryKey,'document-preview',document.id],
    queryFn: ()=>vendorAdmin.document(document.id),
    retry:false, gcTime:0, staleTime:0, refetchOnWindowFocus:false,
  })
  const mime = preview.data?.type?.split(';')[0]
  const image = mime && ['image/png','image/jpeg','image/webp','image/avif'].includes(mime)

  async function download() {
    setDownloading(true)
    setError('')
    try {
      const { url } = await vendorAdmin.document(document.id,true)
      const link = window.document.createElement('a')
      link.href = url
      link.referrerPolicy = 'no-referrer'
      link.click()
    } catch (problem) {
      setError(problem instanceof Error?problem.message:'Download failed.')
    } finally {
      setDownloading(false)
    }
  }

  return <VendorDialog title={document.filename || document.document_type} close={close} wide>
    <div className="admin-vendor-actions">
      {preview.data && (mime==='application/pdf'||image) && <a className="admin-button" href={preview.data.url} target="_blank" rel="noopener noreferrer"><ExternalLink /> Open full size</a>}
      <button className="admin-button" type="button" onClick={()=>void download()} disabled={downloading}><Download /> {downloading?'Preparing…':'Download'}</button>
      <button className="admin-button" type="button" onClick={close}>Close</button>
    </div>
    {preview.isLoading && <VendorLoading />}
    {preview.isError && <p className="admin-error" role="alert">{preview.error.message}</p>}
    {error && <p className="admin-error" role="alert">{error}</p>}
    {preview.data && (mime==='application/pdf' ? <iframe title="PDF document preview" src={preview.data.url} sandbox="" referrerPolicy="no-referrer" />
      : image ? <img alt={document.document_type} src={preview.data.url} referrerPolicy="no-referrer" />
      : <VendorEmpty>Preview is unavailable for this file type. Use the secure download to inspect it.</VendorEmpty>)}
  </VendorDialog>
}

function Fields({ values }: { values: [string, ReactNode][] }) {
  return <dl className="admin-kv admin-vendor-breakable">
    {values.map(([label,value])=><div key={label} style={{display:'contents'}}><dt>{label}</dt><dd>{value??'—'}</dd></div>)}
  </dl>
}

function ProfileContent({ profile, tab, verification, setAction, setPreview, openDocuments }: {
  profile: VendorProfile
  tab: Tab
  verification: CategoryVerification | undefined
  setAction: (action: Action) => void
  setPreview: (value: VendorProfile['documents'][number]) => void
  openDocuments: () => void
}) {
  const { account, addresses, documents, categories, agreements, bank_accounts, activity } = profile
  if (tab==='overview') return <Fields values={[
    ['Vendor ID',account.id],['Account owner',account.owner_name],['Registration date',vendorDate(account.created_at)],
    ['Submission date',vendorDate(account.submitted_at)],['Onboarding',account.onboarding_completed?'Submitted':`Step ${account.onboarding_step} of 7`],
    ['Last reviewed',vendorDate(account.reviewed_at)],['Approved',vendorDate(account.approved_at)],['Latest review remarks',account.verification_remarks],
  ]} />
  if (tab==='business') return <Fields values={[
    ['Owner',account.owner_name],['Email',account.business_email],['Phone',account.business_phone],['Business name',account.business_name],
    ['Store name',account.store_name],['Business type',account.business_type],['Description',account.business_description],
    ['Website',account.website_url],['Year established',account.year_established],['Requested categories',categories.map(item=>item.name).join(', ') || null],
  ]} />
  if (tab==='categories') return verification
    ? <VendorCategoryReview categories={verification.categories} review={setAction} openDocuments={openDocuments} />
    : null
  if (tab==='addresses') return addresses.length ? <VendorTable columns={['Type','Address','City','State','Postcode','Country']}>
    {addresses.map(item=><tr key={item.id}><td>{item.address_type}</td><td>{[item.address_line1,item.address_line2].filter(Boolean).join(', ')}</td>
      <td>{item.city}</td><td>{item.state??'—'}</td><td>{item.postal_code}</td><td>{item.country}</td></tr>)}
  </VendorTable> : <VendorEmpty>No addresses were submitted.</VendorEmpty>
  if (tab==='documents') return documents.length ? <VendorTable columns={['Type','File','Uploaded','Status','Expiry','Reviewed','Notes','Actions']}>
    {documents.map(item=>{
      const review = verification?.documents[item.id]
      const missingExpiry = item.status==='verified' && review?.expiry_required && !review.expires_on
      return <tr key={item.id}>
      <td>{item.document_type}</td><td>{item.filename}</td><td>{vendorDate(item.created_at)}</td>
      <td><VendorStatusBadge status={review?.expired?'expired':item.status} /></td>
      <td>{vendorDate(review?.expires_on ?? null)}</td><td>{vendorDate(item.reviewed_at)}<div>{item.reviewed_by}</div></td>
      <td>{item.review_note||'—'}</td>
      <td><div className="admin-vendor-actions">
        {item.preview_available
          ? <button className="admin-button" onClick={()=>setPreview(item)}>Preview or download</button>
          : <span>Private file unavailable</span>}
        {review?.can_review && (item.status==='pending' || missingExpiry) && item.preview_available && <button className="admin-button"
          onClick={()=>setAction({operation:'verify_document',evidence:item.id,expiryRequired:review.expiry_required})}>{missingExpiry?'Record expiry':'Verify'}</button>}
        {review?.can_review && item.status!=='rejected' && <>
          <button className="admin-button" onClick={()=>setAction({operation:'reject_document',evidence:item.id})}>Reject</button>
          <button className="admin-button" onClick={()=>setAction({operation:'replace_document',evidence:item.id})}>Request replacement</button>
        </>}
      </div></td>
    </tr>
    })}
  </VendorTable> : <VendorEmpty>No documents were uploaded for this vendor.</VendorEmpty>
  if (tab==='bank') return bank_accounts.length ? <VendorTable columns={['Account holder','Bank','Branch','Account number']}>
    {bank_accounts.map(item=><tr key={item.id}><td>{item.account_holder_name}</td><td>{item.bank_name}</td><td>{item.branch??'—'}</td><td>{item.account_on_file?'•••• ••••':'—'}</td></tr>)}
  </VendorTable> : <VendorEmpty>No bank details were submitted.</VendorEmpty>
  if (tab==='agreements') return agreements.length ? <VendorTable columns={['Agreement version','Accepted']}>
    {agreements.map(item=><tr key={item.id}><td>{item.agreement_version}</td><td>{vendorDate(item.accepted_at)}</td></tr>)}
  </VendorTable> : <VendorEmpty>No agreement acceptance was recorded.</VendorEmpty>
  return activity.length ? <VendorTable columns={['Action','Admin','Date','Remarks']}>
    {activity.map(item=><tr key={item.id}><td>{item.action.replace(/^vendor\./,'').replaceAll('_',' ')}</td>
      <td>{item.actor_id??'—'}</td><td>{new Date(item.created_at).toLocaleString('en-IN',{timeZone:'Asia/Kolkata'})}</td><td>{item.note??'—'}</td></tr>)}
  </VendorTable> : <VendorEmpty>No administrative review activity has been recorded.</VendorEmpty>
}

export default function VendorProfilePage() {
  const { id = '' } = useParams()
  const [params,setParams] = useSearchParams()
  const [action,setAction] = useState<Action|null>(null)
  const [preview,setPreview] = useState<VendorProfile['documents'][number]|null>(null)
  const valid = /^[a-f\d]{8}-(?:[a-f\d]{4}-){3}[a-f\d]{12}$/i.test(id)
  const profile = useQuery({ queryKey:[...vendorQueryKey,'profile',id], queryFn:()=>vendorAdmin.profile(id), enabled:valid, retry:false })
  const selected = params.get('tab') ?? 'overview'
  const tab: Tab = Object.hasOwn(tabs,selected) ? selected as Tab : 'overview'
  const reviewingEvidence = tab==='categories' || tab==='documents'
  const verification = useQuery({
    queryKey:[...vendorQueryKey,'category-verification',id],
    queryFn:()=>vendorAdmin.categoryVerification(id),
    enabled:valid && reviewingEvidence,
    retry:false,
  })
  if (!valid) return <><VendorHeading title="Vendor profile" /><VendorEmpty>Vendor ID is invalid.</VendorEmpty></>
  if (profile.isLoading) return <><VendorHeading title="Vendor profile" /><VendorLoading /></>
  if (profile.isError) return <><VendorHeading title="Vendor profile">
    <VendorRefresh refresh={()=>void profile.refetch()} fetching={profile.isFetching} />
  </VendorHeading><p className="admin-error" role="alert">{profile.error.message}</p></>

  if (!profile.data) return null
  const { account, requirements } = profile.data
  const actions: VendorAction[] = account.status==='pending_verification' && account.onboarding_completed
    ? ['start','corrections','reject'] : account.status==='under_review'
      ? ['approve','corrections','reject'] : account.status==='approved'
        ? ['suspend'] : account.status==='suspended' && account.approved_at ? ['reactivate'] : []

  return <>
    <header className="admin-page-header">
      <div className="admin-vendor-profile-heading"><VendorLogo url={account.logo_url} />
        <div><h1>{account.store_name}</h1><p>{account.business_name} · {account.id}</p><VendorStatusBadge status={account.status} /></div>
      </div>
      <div className="admin-actions"><Link className="admin-button" to="/admin/vendors">All Vendors</Link>
        <VendorRefresh refresh={()=>void profile.refetch()} fetching={profile.isFetching} />
      </div>
    </header>
    {actions.length>0 && <section className="admin-panel admin-vendor-panel">
      <header><h2>Account verification</h2></header>
      {requirements.length>0 && <div className="admin-notice"><strong>Outstanding checks</strong>
        <ul className="admin-vendor-requirements">{requirements.map(item=><li key={item}>{item}</li>)}</ul>
      </div>}
      <div className="admin-vendor-actions">{actions.map(operation=><button type="button" key={operation}
        className={`admin-button ${operation==='approve'||operation==='start'?'primary':''}`}
        onClick={()=>setAction({operation})} disabled={operation==='approve'&&requirements.length>0}>{accountActions[operation]}</button>)}</div>
    </section>}
    <nav className="admin-form-tabs" aria-label="Vendor profile sections">
      {Object.entries(tabs).map(([key,label])=><button type="button" key={key} onClick={()=>setParams(key==='overview'?{}:{tab:key})}
        aria-pressed={tab===key} className={tab===key?'active':undefined}>{label}</button>)}
    </nav>
    <section className="admin-panel" aria-label={tabs[tab]}>
      <header><h2>{tabs[tab]}</h2></header>
      {reviewingEvidence && verification.isLoading && <VendorLoading />}
      {reviewingEvidence && verification.isError && <p className="admin-error" role="alert">{verification.error.message}</p>}
      <ProfileContent profile={profile.data} tab={tab} verification={verification.data}
        setAction={setAction} setPreview={setPreview} openDocuments={()=>setParams({tab:'documents'})} />
      {tab==='overview' && <div className="admin-vendor-actions admin-vendor-profile-links">
        {([['products','Products'],['inventory','Inventory'],['orders','Orders'],['custom-requests','Custom Requests'],
          ['quotations','Quotations'],['settlements','Finance'],['support','Support']] as const).map(([path,label])=>
          <Link className="admin-button" key={path} to={`/admin/vendors/${path}?vendor=${account.id}`}>{label}</Link>)}
      </div>}
    </section>
    {action && <ReviewDialog vendor={id} action={action} close={()=>setAction(null)} />}
    {preview && <DocumentDialog document={preview} close={()=>setPreview(null)} />}
  </>
}
