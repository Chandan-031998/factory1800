import { useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { Link } from 'react-router-dom'
import { requireSupabase } from '../../lib/supabase'
import type { Json } from '../../types/database.types'
import { categoryService } from '../../services/category'
import { categoryPath, config, pathMeta, type SeoSettings } from './metadata.mjs'
import { seoSettingsKey, useSeoSettings } from './settings'

type Report = {
  generatedAt:string; source:string; publicUrls:number; indexableUrls:number; products:number
  missingMetadata:string[]; duplicateTitles:string[][]; duplicateDescriptions:string[][]
  brokenLinks?:string[]; missingImageAlt:{slug:string;image:number}[]
}
const tabs = ['Homepage','Categories & Pages','Products & Slugs','Social & Icons','Brand','Redirects','Sitemap & Audit'] as const

export default function AdminSeo() {
  const [tab,setTab] = useState<typeof tabs[number]>('Homepage')
  const [path,setPath] = useState('/')
  const [notice,setNotice] = useState('')
  const [dirty,setDirty] = useState(false)
  const client = useQueryClient()
  const settings = useSeoSettings()
  const categories = useQuery({queryKey:['seo-categories'],queryFn:categoryService.list,retry:false})
  const access = useQuery({queryKey:['seo-admin-access'],retry:false,queryFn:async () => {
    const {data,error}=await requireSupabase().rpc('can_manage_business')
    if (error) throw error
    return data
  }})
  const report = useQuery({queryKey:['seo-build-report'],enabled:tab==='Sitemap & Audit',retry:false,queryFn:async () => {
    const response = await fetch('/seo-status.json')
    if (!response.ok || !response.headers.get('content-type')?.includes('json')) throw new Error('No build report is available.')
    return await response.json() as Report
  }})
  const current = settings.data?.settings
  const pages = [...new Set([...Object.keys(config.categories),...Object.keys(config.pages).filter(item => item!=='/'),
    ...Object.values(config.redirects),...((categories.data??[]).map(item=>categoryPath(item.slug)))])]
  const save = useMutation({mutationFn:async (next:SeoSettings) => {
    const updatedAt=settings.data?.updatedAt
    if (!updatedAt) throw new Error('The SEO settings migration is required.')
    const {error}=await requireSupabase().rpc('save_storefront_seo',{payload:next as Json,expected_updated_at:updatedAt})
    if (error) throw error
  },onSuccess:async () => {
    setNotice('SEO settings saved. Regenerate the static pages and sitemap to publish the changes.')
    setDirty(false)
    await client.invalidateQueries({queryKey:[seoSettingsKey]})
  }})
  const selectTab = (next:typeof tabs[number]) => {
    if (dirty && !window.confirm('Discard unsaved SEO changes?')) return
    setTab(next);setPath(next==='Homepage'?'/':'/sarees');setDirty(false);setNotice('');save.reset()
  }
  const change = () => {setDirty(true);setNotice('')}
  if (access.isPending) return <p role="status">Checking SEO management access…</p>
  if (!access.data) return <p role="alert">SEO management requires an authorised administrator with MFA.</p>
  const editor = tab==='Homepage'||tab==='Categories & Pages'
  const override = current?.pages?.[path]
  const defaults = pathMeta(path)
  return <>
    <header className="admin-page-header"><div><h1>SEO Management</h1><p>Manage search appearance and review the latest static build.</p></div></header>
    <nav className="business-admin-tabs" aria-label="SEO settings">
      {tabs.map(item => <button key={item} className="admin-button" aria-current={item===tab?'page':undefined}
        onClick={()=>selectTab(item)}>{item}</button>)}
    </nav>
    <section className="admin-panel">
      {notice && <p role="status">{notice}</p>}
      {save.error && <p role="alert">{save.error.message}</p>}
      {!current && !settings.isPending && <p role="alert">Stored SEO settings are unavailable. Apply the SEO migration to enable edits.</p>}
      {tab==='Categories & Pages' && <label className="admin-field">Page or category
        <select value={path} onChange={event => {
          if (!dirty || window.confirm('Discard unsaved SEO changes?')) {setPath(event.target.value);setDirty(false);setNotice('');save.reset()}
        }}>{pages.map(item => <option key={item} value={item}>{item}</option>)}</select>
      </label>}
      {editor && current && <PageEditor key={path+(settings.data?.updatedAt??'')} path={path} override={override} defaults={defaults}
        pending={save.isPending} onChange={change} onReset={()=>{setDirty(false);setNotice('');save.reset()}}
        onSave={value=>save.mutate({...current,pages:{...current.pages,[path]:value},redirects:current.redirects??{}})}/>}
      {tab==='Products & Slugs' && <><h2>Product metadata and URLs</h2><p>Open a product to update its SEO title, description, slug or image alternative text.</p>
        <Link to="/admin/products">Browse products</Link>
        <p>Add a permanent redirect from the previous URL after changing a published slug.</p></>}
      {tab==='Brand' && <><h2>{config.brand}</h2><p>{config.legalName}</p><p>{config.origin}</p><p>{config.instagram}</p>
        <Link to="/admin/settings/business-legal">Business &amp; Legal Information</Link></>}
      {tab==='Social & Icons' && current && <form key={settings.data?.updatedAt??''} className="admin-form" onChange={change} onSubmit={event=>{
        event.preventDefault()
        const form=new FormData(event.currentTarget)
        const next={...current}
        const social=String(form.get('social')??'').trim(), favicon=String(form.get('favicon')??'').trim()
        if (social) next.socialImage=social
        else delete next.socialImage
        if (favicon) next.favicon=favicon
        else delete next.favicon
        save.mutate(next)
      }}><label className="admin-field">Default sharing image<input name="social" placeholder={config.socialImage} defaultValue={current.socialImage}/></label>
        <label className="admin-field">Search favicon PNG URL<input name="favicon" placeholder="/favicon-96x96.png" defaultValue={current.favicon}/></label>
        <p>Use a 1200 × 630 sharing image and a square favicon. Leave either field empty to use the packaged asset.</p>
        <button className="admin-button primary" disabled={save.isPending}>Save social settings</button></form>}
      {tab==='Redirects' && current && <RedirectEditor key={settings.data?.updatedAt??''} redirects={current.redirects??{}}
        activePaths={pages} busy={save.isPending} onChange={change}
        onSave={redirects=>save.mutate({...current,redirects})}/>}
      {tab==='Sitemap & Audit' && <>
        <h2>Latest static build</h2><p><a href="/sitemap.xml" target="_blank" rel="noopener noreferrer">Open sitemap index</a></p>
        {report.isPending && <p role="status">Loading build results…</p>}
        {report.isError && <p role="alert">{report.error.message}</p>}
        {report.data && <Audit report={report.data}/>}
      </>}
    </section>
  </>
}

function PageEditor({path,override,defaults,pending,onChange,onReset,onSave}:{
  path:string;override?:NonNullable<SeoSettings['pages']>[string];defaults?:[string,string,string];pending:boolean
  onChange:()=>void;onReset:()=>void;onSave:(value:NonNullable<SeoSettings['pages']>[string])=>void
}) {
  const initial={ title:override?.title??'',description:override?.description??'',image:override?.image??'',noindex:override?.noindex??false }
  const [form,setForm]=useState(initial)
  return <form className="admin-form" onChange={onChange} onSubmit={event=>{
    event.preventDefault();onSave({...Object.fromEntries(Object.entries(form).filter(([,value])=>value!=='')),noindex:form.noindex})
  }}>
    <label className="admin-field">SEO title<input value={form.title} placeholder={defaults?.[1]} maxLength={160}
      onChange={event=>setForm({...form,title:event.target.value})}/></label>
    <label className="admin-field">Meta description<textarea rows={3} value={form.description} placeholder={defaults?.[2]} maxLength={350}
      onChange={event=>setForm({...form,description:event.target.value})}/></label>
    <label className="admin-field">Sharing image URL<input value={form.image} onChange={event=>setForm({...form,image:event.target.value})}/></label>
    <label><input type="checkbox" checked={form.noindex} onChange={event=>setForm({...form,noindex:event.target.checked})}/> Exclude this page from indexing</label>
    <div className="admin-search-preview"><span>{config.origin+path}</span>
      <strong>{form.title||defaults?.[1]||config.brand}</strong><p>{form.description||defaults?.[2]}</p>
      <small>{form.noindex?'Noindex requested':'Default indexability applies'}</small></div>
    <button className="admin-button primary" disabled={pending}>Save SEO</button>
    <button type="button" className="admin-button" onClick={()=>{setForm(initial);onReset()}}>Cancel</button>
  </form>
}

function RedirectEditor({redirects,activePaths,busy,onChange,onSave}:{
  redirects:Record<string,string>;activePaths:string[];busy:boolean;onChange:()=>void;onSave:(value:Record<string,string>)=>void
}) {
  const [rows,setRows]=useState(Object.entries(redirects))
  const [error,setError]=useState('')
  return <form className="admin-form" onChange={onChange} onSubmit={event=>{
    event.preventDefault()
    const paths = new Set<string>()
    for (const [from,to] of rows) {
      const valid=/^\/[a-z0-9-]+(?:\/[a-z0-9-]+)*$/
      if (!valid.test(from)||!(to==='/'||valid.test(to))||from===to||paths.has(from)||activePaths.includes(from)||
        Object.hasOwn(config.redirects,from)||rows.some(([other])=>other===to)) {
        setError('Use unique old paths and direct, current destinations.');return
      }
      paths.add(from)
    }
    setError('');onSave(Object.fromEntries(rows))
  }}>
    {rows.map(([from,to],index)=><div className="business-form-grid" key={index}>
      <label className="admin-field">Old path<input value={from} required onChange={event=>setRows(rows.map((row,i)=>i===index?[event.target.value,to]:row))}/></label>
      <label className="admin-field">Destination<input value={to} required onChange={event=>setRows(rows.map((row,i)=>i===index?[from,event.target.value]:row))}/></label>
      <button type="button" className="admin-button" onClick={()=>{setRows(rows.filter((_,i)=>i!==index));onChange()}}>Remove redirect</button>
    </div>)}
    {error && <p role="alert">{error}</p>}
    <button type="button" className="admin-button" onClick={()=>{setRows([...rows,['','']]);onChange()}}>Add redirect</button>
    <button className="admin-button primary" disabled={busy}>Save redirects</button>
  </form>
}

function Audit({report}:{report:Report}) {
  const groups = [
    ['Missing metadata',report.missingMetadata],
    ['Duplicate titles',report.duplicateTitles.map(group=>group.join(', '))],
    ['Duplicate descriptions',report.duplicateDescriptions.map(group=>group.join(', '))],
    ['Broken internal links',report.brokenLinks??[]],
    ['Missing image alt text',report.missingImageAlt.map(item=>`/products/${item.slug} · image ${item.image}`)],
  ] as const
  return <>
    <p>{new Date(report.generatedAt).toLocaleString('en-IN')} · {report.source}</p>
    <p>{report.publicUrls} public URLs · {report.indexableUrls} indexable · {report.products} products</p>
    {groups.map(([title,items])=><section key={title}><h3>{title}</h3>
      {items.length ? <ul>{items.map(item=><li key={item}>{item}</li>)}</ul> : <p>No issues detected in this build.</p>}
    </section>)}
  </>
}
