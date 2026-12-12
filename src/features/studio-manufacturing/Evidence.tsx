import { useState } from 'react'
import { useQuery } from '@tanstack/react-query'
import { useAuth } from '../../context/AuthContext'
import { ErrorText } from '../studio-management/shared'
import { useTask } from '../studio-management/useTask'
import { manufacturing, manufacturingKey, type Asset } from './api'

function EvidenceRow({ file, remove, disabled }: {file:Asset;remove?:()=>void;disabled:boolean}) {
  const {user}=useAuth()
  const {busy,error,run}=useTask()
  const signed=useQuery({queryKey:[...manufacturingKey,'file',user?.id,file.bucket,file.id],queryFn:()=>manufacturing.signed(file),
    enabled:Boolean(user && file.mime_type.startsWith('image/') && file.uploaded!==false),retry:false,gcTime:60000,staleTime:40000})
  return <li>
    {signed.data&&<img src={signed.data} alt={file.filename} referrerPolicy="no-referrer" loading="lazy"/>}
    {file.uploaded===false?<span>{file.filename} · Upload incomplete</span>:<button className="text-link" type="button" disabled={busy||disabled}
      onClick={()=>void run(async()=>{
        const anchor=document.createElement('a')
        anchor.href=await manufacturing.signed(file,true)
        anchor.rel='noopener noreferrer'
        anchor.click()
      })}>{file.filename}</button>}
    {remove&&<button className="admin-button" type="button" disabled={disabled} onClick={remove}>Remove</button>}
    <ErrorText error={error??signed.error}/>
  </li>
}

export function Evidence({ files, owner, refresh, onUploaded }: {
  files:Asset[]
  owner?:{kind:'portfolio'|'progress'|'inspection';id:string}
  refresh?:()=>Promise<unknown>
  onUploaded?:()=>void
}) {
  const {user}=useAuth()
  const {busy,error,run}=useTask()
  const [progress,setProgress]=useState('')
  return <>
    {files.length>0&&<ul className="studio-workflow-files">{files.map(file=><EvidenceRow key={file.id} file={file} disabled={busy}
      remove={owner&&file.uploader_id===user?.id?()=>void run(async()=>{await manufacturing.remove(file);await refresh?.()}):undefined}/>)}</ul>}
    {owner&&<label className="studio-evidence-picker">Upload images<input type="file" multiple accept="image/jpeg,image/png,image/webp" disabled={busy}
      onChange={event=>{
        const next=[...(event.target.files??[])]
        event.target.value=''
        if(next.length)void run(async()=>{
          try {
            for(const [index,file] of next.entries()){
              setProgress(`Uploading image ${index+1} of ${next.length}`)
              await manufacturing.upload(owner.kind,owner.id,file)
            }
            onUploaded?.()
          } finally {setProgress('');await refresh?.()}
        })
      }}/></label>}
    {progress&&<p role="status">{progress}</p>}
    <ErrorText error={error}/>
  </>
}
